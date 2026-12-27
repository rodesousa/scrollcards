defmodule Scrollcards.Workers.Figure do
  @moduledoc """
  Job Oban (à la demande) : dessine une figure SVG pour une fiche dont la réponse
  est prête (bouton « Dessin » de la carte). Stockée en media content-addressed.
  """

  use Oban.Worker,
    queue: :llm,
    max_attempts: 2,
    unique: [period: 300, fields: [:worker, :args], keys: [:id, :kind]]

  alias Scrollcards.Content.Pastille
  alias Scrollcards.{Content, Figures, Generation, Repo}

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"kind" => "contenu", "id" => id}}) do
    contenu = Content.get_contenu!(id)
    pastille = Repo.get!(Pastille, contenu.pastille_id)

    if is_binary(contenu.body) and contenu.body != "" and is_nil(contenu.figure_media_id) do
      prompt = Content.latest_prompt(pastille.id)

      inputs = %{
        "documents" => documents(pastille),
        "question" => contenu.title,
        "reponse" => contenu.body
      }

      case Generation.generate("figure_fiche", prompt, inputs) do
        {:ok, %{fiches: [%{svg: svg} | _]}} when is_binary(svg) ->
          case Figures.store_contenu_svg(contenu, svg, "llm_figure") do
            {:ok, _} ->
              broadcast(pastille.user_id, pastille.id)
              :ok

            {:error, reason} ->
              {:cancel, inspect(reason)}

            :skip ->
              {:cancel, "no svg"}
          end

        {:error, reason} ->
          {:cancel, inspect(reason)}

        _ ->
          {:cancel, "no figure"}
      end
    else
      :ok
    end
  end

  def perform(%Oban.Job{args: %{"id" => id}}) do
    fiche = Content.get_fiche!(id)

    if is_binary(fiche.reponse) and fiche.reponse != "" and not Content.has_fiche_media?(fiche.id) do
      pastille = Repo.get!(Pastille, fiche.pastille_id)
      prompt = Content.latest_prompt(pastille.id)

      inputs = %{
        "documents" => documents(pastille),
        "question" => fiche.question,
        "reponse" => fiche.reponse
      }

      case Generation.generate("figure_fiche", prompt, inputs) do
        {:ok, %{fiches: [%{svg: svg} | _]}} when is_binary(svg) ->
          case Figures.store_svg(fiche, svg, "llm_figure") do
            {:ok, _fm} ->
              broadcast(pastille.user_id, pastille.id)
              :ok

            {:error, reason} ->
              {:cancel, inspect(reason)}

            :skip ->
              {:cancel, "no svg"}
          end

        {:error, reason} ->
          {:cancel, inspect(reason)}

        _ ->
          {:cancel, "no figure"}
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
