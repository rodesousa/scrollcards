defmodule Scrollcards.Repo.Migrations.WidenPastilleAvatarUrl do
  use Ecto.Migration

  def change do
    alter table(:pastilles) do
      modify :avatar_url, :text
    end
  end
end
