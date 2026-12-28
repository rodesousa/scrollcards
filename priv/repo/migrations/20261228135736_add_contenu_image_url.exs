defmodule Scrollcards.Repo.Migrations.AddContenuImageUrl do
  use Ecto.Migration

  def change do
    alter table(:contenus) do
      add :image_url, :string
    end
  end
end
