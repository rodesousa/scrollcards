defmodule Scrollcards.Workers.FetchFlux do
  @moduledoc "Job Oban : récupère un flux RSS/Atom et crée les contenus dans la pastille."

  use Oban.Worker, queue: :default, max_attempts: 2

  import Ecto.Query

  alias Scrollcards.{Content, Flux, Repo}
  alias Scrollcards.Content.{Contenu, Pastille}

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"pastille_id" => pastille_id}}) do
    pastille = Repo.get!(Pastille, pastille_id)

    case Flux.fetch(pastille.url) do
      {:ok, %{title: feed_title, items: items, image: feed_image}} ->
        existing =
          from(c in Contenu,
            where: c.pastille_id == ^pastille.id and not is_nil(c.source_url),
            select: c.source_url
          )
          |> Repo.all()
          |> MapSet.new()

        new_items =
          items
          # les plus récents d'abord quand le flux donne une date, sinon l'ordre du flux
          |> Enum.sort_by(&{&1.published_at == nil, &1.published_at}, :desc)
          |> Enum.uniq_by(&(&1.link || &1.title))
          |> Enum.reject(fn item -> item.link != nil and MapSet.member?(existing, item.link) end)
          |> Enum.take(30)

        # Les nouveaux articles passent devant les anciens (du plus récent au plus vieux).
        base = Content.min_position_contenu(pastille.id) - length(new_items)

        new_items
        |> Enum.with_index(base)
        |> Enum.each(fn {item, i} ->
          {:ok, _} =
            Content.create_contenu(pastille, %{
              title: item.title || "(sans titre)",
              body: item.body,
              source_url: item.link,
              image_url: item.image_url,
              published_at: item.published_at,
              position: i
            })
        end)

        name = if(feed_title in [nil, ""], do: pastille.name, else: feed_title)

        avatar =
          feed_image || Flux.youtube_channel_avatar(pastille.url) || Flux.favicon(pastille.url) ||
            pastille.avatar_url

        {:ok, _} =
          Content.update_pastille(pastille, %{name: name, status: "prete", avatar_url: avatar})

        broadcast(pastille.user_id, pastille.id)
        :ok

      {:error, reason} ->
        if has_contenus?(pastille.id) do
          # Le flux a déjà des contenus : une erreur passagère de refresh
          # (503, timeout…) ne doit pas casser la pastille. On garde son
          # statut et on laisse Oban retenter.
          broadcast(pastille.user_id, pastille.id)
          {:error, inspect(reason)}
        else
          {:ok, _} = Content.update_pastille(pastille, %{status: "erreur"})
          broadcast(pastille.user_id, pastille.id)
          {:cancel, inspect(reason)}
        end
    end
  end

  defp has_contenus?(pastille_id) do
    Repo.exists?(from(c in Contenu, where: c.pastille_id == ^pastille_id))
  end

  defp broadcast(user_id, pastille_id) do
    Phoenix.PubSub.broadcast(
      Scrollcards.PubSub,
      "user:#{user_id}",
      {:pastille_updated, pastille_id}
    )
  end
end
