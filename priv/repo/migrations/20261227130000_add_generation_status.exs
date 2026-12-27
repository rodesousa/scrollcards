defmodule Scrollcards.Repo.Migrations.AddGenerationStatus do
  use Ecto.Migration

  def change do
    alter table(:pastilles) do
      add :documents, :map
    end

    alter table(:contenus) do
      add :status, :string, null: false, default: "prete"
    end

    alter table(:fiches) do
      add :status, :string, null: false, default: "prete"
    end
  end
end
