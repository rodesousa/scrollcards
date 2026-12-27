defmodule Scrollcards.Repo.Migrations.AddContenuFigureMediaId do
  use Ecto.Migration

  def change do
    alter table(:contenus) do
      add :figure_media_id, references(:media, on_delete: :nilify_all)
    end
  end
end
