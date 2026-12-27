defmodule Scrollcards.Generation.Stub do
  @moduledoc "Générateur factice (tests) : plans et corps déterministes."

  @behaviour Scrollcards.Generation

  @impl true
  def research(prompt) do
    {:ok, %{queries: [String.trim(prompt || "")], freshness: "any"}}
  end

  @impl true
  def generate("plan_contenu", prompt, _inputs) do
    sujet = sujet(prompt)

    titles =
      for i <- 1..3 do
        "Partie #{i} — #{sujet}"
      end

    {:ok, %{contenus: Enum.map(titles, &%{title: &1}), fiches: []}}
  end

  def generate("body_contenu", prompt, inputs) do
    sujet = sujet(prompt)

    {:ok,
     %{
       contenus: [
         %{body: "Contenu (factice) pour « #{inputs["title"]} » à partir de : #{sujet}."}
       ],
       fiches: []
     }}
  end

  def generate("plan_fiches", prompt, _inputs) do
    sujet = sujet(prompt)

    fiches =
      for i <- 1..3 do
        %{question: "Question #{i} : #{sujet} ?"}
      end

    {:ok, %{contenus: [], fiches: fiches}}
  end

  def generate("body_fiche", _prompt, inputs) do
    {:ok, %{contenus: [], fiches: [%{reponse: "Réponse (factice) à : #{inputs["question"]}"}]}}
  end

  def generate(_kind, _prompt, _inputs), do: {:error, :unsupported_kind}

  defp sujet(prompt) do
    case String.trim(prompt || "") do
      "" -> "ton sujet"
      text -> String.slice(text, 0, 60)
    end
  end
end
