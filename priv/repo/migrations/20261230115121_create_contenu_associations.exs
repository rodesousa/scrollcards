defmodule Scrollcards.Repo.Migrations.CreateContenuAssociations do
  use Ecto.Migration

  def change do
    create table(:contenu_associations) do
      add :source_contenu_id, references(:contenus, on_delete: :delete_all), null: false
      add :cible_contenu_id, references(:contenus, on_delete: :delete_all), null: false

      timestamps(type: :utc_datetime_usec)
    end

    create index(:contenu_associations, [:source_contenu_id])
    create unique_index(:contenu_associations, [:cible_contenu_id])
  end
end
