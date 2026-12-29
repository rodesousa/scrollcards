defmodule Scrollcards.Repo.Migrations.AddAvatarUrlToUsers do
  use Ecto.Migration

  def change do
    alter table(:users) do
      add :avatar_url, :text
    end
  end
end
