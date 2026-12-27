defmodule Scrollcards.Repo.Migrations.AddFicheSourceUrl do
  use Ecto.Migration

  def change do
    alter table(:fiches) do
      add :source_url, :string
    end
  end
end
