defmodule Scrollcards.Content.ReviewLog do
  use Ecto.Schema
  import Ecto.Changeset

  schema "review_logs" do
    field :rating, :string
    field :reviewed_at, :utc_datetime_usec
    field :state_before, :string
    field :state_after, :string
    field :due_before, :utc_datetime_usec
    field :due_after, :utc_datetime_usec
    field :stability_after, :float
    field :difficulty_after, :float

    belongs_to :fiche, Scrollcards.Content.Fiche
    timestamps(type: :utc_datetime_usec)
  end

  def changeset(review_log, attrs) do
    review_log
    |> cast(attrs, [
      :fiche_id,
      :rating,
      :reviewed_at,
      :state_before,
      :state_after,
      :due_before,
      :due_after,
      :stability_after,
      :difficulty_after
    ])
    |> validate_required([:fiche_id, :rating, :reviewed_at])
  end
end
