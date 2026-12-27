defmodule Scrollcards.Content.Fiche do
  use Ecto.Schema
  import Ecto.Changeset

  schema "fiches" do
    field :question, :string
    field :reponse, :string
    field :position, :integer
    field :status, :string, default: "prete"
    field :source_url, :string

    belongs_to :pastille, Scrollcards.Content.Pastille
    belongs_to :source_contenu, Scrollcards.Content.Contenu
    has_one :state, Scrollcards.Content.FicheState
    has_many :fiche_media, Scrollcards.Content.FicheMedia
    has_many :review_logs, Scrollcards.Content.ReviewLog
    timestamps(type: :utc_datetime_usec)
  end

  def changeset(fiche, attrs) do
    fiche
    |> cast(attrs, [
      :pastille_id,
      :question,
      :reponse,
      :source_contenu_id,
      :position,
      :status,
      :source_url
    ])
    |> validate_required([:pastille_id, :question])
  end
end
