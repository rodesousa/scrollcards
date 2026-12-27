defmodule Scrollcards.Repo.Migrations.AddPastilleArchivedAt do
  use Ecto.Migration

  def change do
    alter table(:pastilles) do
      add :archived_at, :utc_datetime_usec
    end
  end
end
