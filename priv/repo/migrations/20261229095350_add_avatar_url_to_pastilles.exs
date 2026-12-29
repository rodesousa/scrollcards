defmodule Scrollcards.Repo.Migrations.AddAvatarUrlToPastilles do
  use Ecto.Migration

  def change do
    alter table(:pastilles) do
      add :avatar_url, :string
    end
  end
end
