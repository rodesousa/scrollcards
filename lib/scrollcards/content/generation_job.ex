defmodule Scrollcards.Content.GenerationJob do
  use Ecto.Schema
  import Ecto.Changeset

  schema "generation_jobs" do
    field :kind, :string
    field :prompt, :string
    field :inputs, :map
    field :status, :string, default: "queued"
    field :error, :string

    belongs_to :user, Scrollcards.Accounts.User
    belongs_to :pastille, Scrollcards.Content.Pastille
    timestamps(type: :utc_datetime_usec)
  end

  def changeset(job, attrs) do
    job
    |> cast(attrs, [:user_id, :pastille_id, :kind, :prompt, :inputs, :status, :error])
    |> validate_required([:user_id, :pastille_id, :kind])
  end
end
