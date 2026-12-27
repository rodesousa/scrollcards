defmodule Scrollcards.Content.FicheState do
  use Ecto.Schema
  import Ecto.Changeset

  schema "fiche_states" do
    field :state, :string, default: "learning"
    field :step, :integer
    field :stability, :float
    field :difficulty, :float
    field :due_at, :utc_datetime_usec
    field :last_review_at, :utc_datetime_usec
    field :reps, :integer, default: 0
    field :lapses, :integer, default: 0

    belongs_to :fiche, Scrollcards.Content.Fiche
    timestamps(type: :utc_datetime_usec)
  end

  def changeset(fiche_state, attrs) do
    fiche_state
    |> cast(attrs, [
      :fiche_id,
      :state,
      :step,
      :stability,
      :difficulty,
      :due_at,
      :last_review_at,
      :reps,
      :lapses
    ])
    |> validate_required([:fiche_id, :state, :due_at])
    |> unique_constraint(:fiche_id)
  end
end
