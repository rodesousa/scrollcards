defmodule Scrollcards.Content.FicheMedia do
  use Ecto.Schema
  import Ecto.Changeset

  schema "fiche_media" do
    field :side, :string, default: "question"
    field :position, :integer
    field :caption, :string

    belongs_to :fiche, Scrollcards.Content.Fiche
    belongs_to :media, Scrollcards.Content.Media
    timestamps(type: :utc_datetime_usec)
  end

  def changeset(fiche_media, attrs) do
    fiche_media
    |> cast(attrs, [:fiche_id, :media_id, :side, :position, :caption])
    |> validate_required([:fiche_id, :media_id, :side])
  end
end
