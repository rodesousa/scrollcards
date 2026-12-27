defmodule Scrollcards.Generation do
  @moduledoc """
  Génération de contenu / de fiches à partir d'une demande (prompt + inputs).

  Implémentation du POC : `Scrollcards.Generation.Stub` (déterministe, sans LLM).
  Le contrat est volontairement petit pour brancher plus tard un agent ou un appel LLM.
  """

  @callback generate(kind :: String.t(), prompt :: String.t() | nil, inputs :: map() | nil) ::
              {:ok,
               %{
                 contenus: [%{title: String.t(), body: String.t()}],
                 fiches: [%{question: String.t(), reponse: String.t()}]
               }}
              | {:error, term()}

  @callback research(prompt :: String.t() | nil) ::
              {:ok, %{queries: [String.t()], freshness: String.t()}} | {:error, term()}

  def impl do
    Application.get_env(:scrollcards, :generation, Scrollcards.Generation.Stub)
  end

  def generate(kind, prompt, inputs), do: impl().generate(kind, prompt, inputs)

  @doc "Transforme une demande en requêtes de recherche + fraîcheur (day|week|month|any)."
  def research(prompt), do: impl().research(prompt)
end
