defmodule Scrollcards.Content.Pastille do
  use Ecto.Schema
  import Ecto.Changeset

  schema "pastilles" do
    field :kind, :string
    field :status, :string, default: "prete"
    field :name, :string
    field :url, :string
    field :position, :integer
    field :documents, :map
    field :avatar_url, :string
    field :archived_at, :utc_datetime_usec

    belongs_to :user, Scrollcards.Accounts.User
    has_many :contenus, Scrollcards.Content.Contenu
    has_many :fiches, Scrollcards.Content.Fiche
    timestamps(type: :utc_datetime_usec)
  end

  @kinds ~w(flux contenu fiches)
  @statuses ~w(en_cours prete erreur)

  def kinds, do: @kinds

  def changeset(pastille, attrs) do
    pastille
    |> cast(attrs, [:kind, :status, :name, :url, :position, :documents, :avatar_url, :archived_at])
    |> validate_required([:kind, :status, :name])
    |> validate_inclusion(:kind, @kinds)
    |> validate_inclusion(:status, @statuses)
  end
end
