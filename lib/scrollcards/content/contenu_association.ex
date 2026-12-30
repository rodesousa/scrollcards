defmodule Scrollcards.Content.ContenuAssociation do
  use Ecto.Schema
  import Ecto.Changeset

  schema "contenu_associations" do
    field :prompt, :string
    belongs_to :source_contenu, Scrollcards.Content.Contenu
    belongs_to :cible_contenu, Scrollcards.Content.Contenu

    timestamps(type: :utc_datetime_usec)
  end

  def changeset(association, attrs) do
    association
    |> cast(attrs, [:source_contenu_id, :cible_contenu_id, :prompt])
    |> validate_required([:source_contenu_id, :cible_contenu_id])
    |> unique_constraint(:cible_contenu_id)
  end
end
