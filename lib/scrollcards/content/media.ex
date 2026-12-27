defmodule Scrollcards.Content.Media do
  use Ecto.Schema
  import Ecto.Changeset

  schema "media" do
    field :sha256, :string
    field :mime, :string
    field :bytes, :integer
    field :width, :integer
    field :height, :integer
    field :origin, :string
    field :alt, :string
    timestamps(type: :utc_datetime_usec)
  end

  def changeset(media, attrs) do
    media
    |> cast(attrs, [:sha256, :mime, :bytes, :width, :height, :origin, :alt])
    |> validate_required([:sha256, :mime])
    |> unique_constraint(:sha256)
  end
end
