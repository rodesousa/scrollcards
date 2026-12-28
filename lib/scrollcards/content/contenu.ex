defmodule Scrollcards.Content.Contenu do
  use Ecto.Schema
  import Ecto.Changeset

  schema "contenus" do
    field :title, :string
    field :body, :string
    field :source_url, :string
    field :image_url, :string
    field :published_at, :utc_datetime_usec
    field :position, :integer
    field :status, :string, default: "prete"

    belongs_to :pastille, Scrollcards.Content.Pastille
    belongs_to :figure_media, Scrollcards.Content.Media, foreign_key: :figure_media_id
    timestamps(type: :utc_datetime_usec)
  end

  def changeset(contenu, attrs) do
    contenu
    |> cast(attrs, [
      :pastille_id,
      :title,
      :body,
      :source_url,
      :image_url,
      :published_at,
      :position,
      :status,
      :figure_media_id
    ])
    |> validate_required([:pastille_id, :title])
  end
end
