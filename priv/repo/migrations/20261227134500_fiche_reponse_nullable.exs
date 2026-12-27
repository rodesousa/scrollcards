defmodule Scrollcards.Repo.Migrations.FicheReponseNullable do
  use Ecto.Migration

  def change do
    alter table(:fiches) do
      modify :reponse, :text, null: true
    end
  end
end
