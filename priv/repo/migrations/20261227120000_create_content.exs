defmodule Scrollcards.Repo.Migrations.CreateContent do
  use Ecto.Migration

  def change do
    # Ancienne itération (decks/cards) — remplacée par le modèle de la spec
    drop_if_exists table(:review_logs)
    drop_if_exists table(:card_states)
    drop_if_exists table(:cards)
    drop_if_exists table(:decks)

    create table(:users) do
      add :email, :string, null: false
      add :hashed_password, :string, null: false
      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:users, [:email])

    create table(:pastilles) do
      add :user_id, references(:users, on_delete: :delete_all), null: false
      # flux | contenu | fiches
      add :kind, :string, null: false
      # en_cours | prete | erreur
      add :status, :string, null: false, default: "prete"
      add :name, :string, null: false
      add :url, :string
      add :position, :integer
      timestamps(type: :utc_datetime_usec)
    end

    create index(:pastilles, [:user_id])

    create table(:contenus) do
      add :pastille_id, references(:pastilles, on_delete: :delete_all), null: false
      add :title, :string
      add :body, :text
      add :source_url, :string
      add :published_at, :utc_datetime_usec
      add :position, :integer
      timestamps(type: :utc_datetime_usec)
    end

    create index(:contenus, [:pastille_id])

    create table(:fiches) do
      add :pastille_id, references(:pastilles, on_delete: :delete_all), null: false
      add :question, :text, null: false
      add :reponse, :text, null: false
      add :source_contenu_id, references(:contenus, on_delete: :nilify_all)
      add :position, :integer
      timestamps(type: :utc_datetime_usec)
    end

    create index(:fiches, [:pastille_id])

    create table(:fiche_states) do
      add :fiche_id, references(:fiches, on_delete: :delete_all), null: false
      add :state, :string, null: false, default: "learning"
      add :step, :integer
      add :stability, :float
      add :difficulty, :float
      add :due_at, :utc_datetime_usec, null: false
      add :last_review_at, :utc_datetime_usec
      add :reps, :integer, null: false, default: 0
      add :lapses, :integer, null: false, default: 0
      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:fiche_states, [:fiche_id])

    create table(:review_logs) do
      add :fiche_id, references(:fiches, on_delete: :delete_all), null: false
      add :rating, :string, null: false
      add :reviewed_at, :utc_datetime_usec, null: false
      add :state_before, :string
      add :state_after, :string
      add :due_before, :utc_datetime_usec
      add :due_after, :utc_datetime_usec
      add :stability_after, :float
      add :difficulty_after, :float
      timestamps(type: :utc_datetime_usec)
    end

    create index(:review_logs, [:fiche_id])

    create table(:generation_jobs) do
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :pastille_id, references(:pastilles, on_delete: :delete_all), null: false
      # fiches | contenu | flux
      add :kind, :string, null: false
      add :prompt, :text
      add :inputs, :map
      add :status, :string, null: false, default: "queued"
      add :error, :text
      timestamps(type: :utc_datetime_usec)
    end

    create table(:media) do
      add :sha256, :string, null: false
      add :mime, :string, null: false
      add :bytes, :integer
      add :width, :integer
      add :height, :integer
      add :origin, :string
      add :alt, :string
      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:media, [:sha256])

    create table(:fiche_media) do
      add :fiche_id, references(:fiches, on_delete: :delete_all), null: false
      add :media_id, references(:media, on_delete: :delete_all), null: false
      add :side, :string, null: false, default: "question"
      add :position, :integer
      add :caption, :string
      timestamps(type: :utc_datetime_usec)
    end
  end
end
