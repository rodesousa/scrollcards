defmodule Scrollcards.Workers.Body do
  @moduledoc """
  Job Oban (étape 2) : génère le corps d'un contenu ou la réponse d'une fiche.
  Déclenché par le warm-up du plan, puis à la demande (scroll).
  """

  use Oban.Worker, queue: :llm, max_attempts: 2

  alias Scrollcards.{Content, Figures, Generation, Repo}
  alias Scrollcards.Content.Pastille

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"kind" => "contenu", "id" => id}}) do
    contenu = Content.get_contenu!(id)

    if contenu.status == "en_cours" do
      pastille = Repo.get!(Pastille, contenu.pastille_id)
      prompt = Content.latest_prompt(pastille.id)

      inputs = %{
        "documents" => documents(pastille),
        "title" => contenu.title
      }

      case Generation.generate("body_contenu", prompt, inputs) do
        {:ok, %{contenus: [contenu_out | _]}} ->
          {:ok, _} = Content.update_contenu(contenu, %{body: contenu_out.body, status: "prete"})
          _ = Figures.store_contenu_svg(contenu, Map.get(contenu_out, :svg), "llm_body")
          broadcast(pastille.user_id, pastille.id)
          :ok

        {:error, reason} ->
          {:ok, _} = Content.update_contenu(contenu, %{status: "erreur"})
          broadcast(pastille.user_id, pastille.id)
          {:cancel, inspect(reason)}

        _ ->
          {:cancel, "no body"}
      end
    else
      :ok
    end
  end

  def perform(%Oban.Job{args: %{"kind" => "fiche", "id" => id}}) do
    fiche = Content.get_fiche!(id)

    if fiche.status == "en_cours" do
      pastille = Repo.get!(Pastille, fiche.pastille_id)
      prompt = Content.latest_prompt(pastille.id)

      inputs = %{
        "documents" => documents(pastille),
        "question" => fiche.question
      }

      case Generation.generate("body_fiche", prompt, inputs) do
        {:ok, %{fiches: [fiche_out | _]}} ->
          {:ok, _} = Content.update_fiche(fiche, %{reponse: fiche_out.reponse, status: "prete"})
          {:ok, _} = Content.ensure_fiche_state(fiche)
          broadcast(pastille.user_id, pastille.id)
          :ok

        {:error, reason} ->
          {:ok, _} = Content.update_fiche(fiche, %{status: "erreur"})
          broadcast(pastille.user_id, pastille.id)
          {:cancel, inspect(reason)}

        _ ->
          {:cancel, "no reponse"}
      end
    else
      :ok
    end
  end

  defp documents(%Pastille{documents: %{"list" => docs}}) when is_list(docs), do: docs
  defp documents(_), do: []

  defp broadcast(user_id, pastille_id) do
    Phoenix.PubSub.broadcast(
      Scrollcards.PubSub,
      "user:#{user_id}",
      {:pastille_updated, pastille_id}
    )
  end
end
