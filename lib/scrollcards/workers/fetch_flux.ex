defmodule Scrollcards.Workers.FetchFlux do
  @moduledoc "Job Oban : récupère un flux RSS/Atom et crée les contenus dans la pastille."

  use Oban.Worker, queue: :default, max_attempts: 2

  alias Scrollcards.{Content, Flux, Repo}
  alias Scrollcards.Content.Pastille

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"pastille_id" => pastille_id}}) do
    pastille = Repo.get!(Pastille, pastille_id)

    case Flux.fetch(pastille.url) do
      {:ok, %{title: feed_title, items: items}} ->
        items
        |> Enum.with_index()
        |> Enum.each(fn {item, i} ->
          {:ok, _} =
            Content.create_contenu(pastille, %{
              title: item.title || "(sans titre)",
              body: item.body,
              source_url: item.link,
              published_at: item.published_at,
              position: i
            })
        end)

        name = if(feed_title in [nil, ""], do: pastille.name, else: feed_title)
        {:ok, _} = Content.update_pastille(pastille, %{name: name, status: "prete"})
        broadcast(pastille.user_id, pastille.id)
        :ok

      {:error, reason} ->
        {:ok, _} = Content.update_pastille(pastille, %{status: "erreur"})
        broadcast(pastille.user_id, pastille.id)
        {:cancel, inspect(reason)}
    end
  end

  defp broadcast(user_id, pastille_id) do
    Phoenix.PubSub.broadcast(
      Scrollcards.PubSub,
      "user:#{user_id}",
      {:pastille_updated, pastille_id}
    )
  end
end
