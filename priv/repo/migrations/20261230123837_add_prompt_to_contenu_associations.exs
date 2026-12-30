defmodule Scrollcards.Repo.Migrations.AddPromptToContenuAssociations do
  use Ecto.Migration

  def up do
    alter table(:contenu_associations) do
      add :prompt, :text
    end

    # Rétro-remplit le prompt saisi pour les associations déjà créées.
    execute("""
    update contenu_associations a
    set prompt = sub.q
    from (
      select distinct on (j.pastille_id, j.inputs->>'source_contenu_id')
        j.pastille_id,
        j.inputs->>'source_contenu_id' as source_id,
        substring(j.prompt from 'Demande : (.*?)\\n\\nContenu de départ') as q
      from generation_jobs j
      where j.inputs->>'source_contenu_id' is not null
      order by j.pastille_id, j.inputs->>'source_contenu_id', j.id desc
    ) sub
    where a.source_contenu_id::text = sub.source_id
      and a.prompt is null
      and sub.q is not null
      and a.source_contenu_id in (select id from contenus where pastille_id = sub.pastille_id)
    """)
  end

  def down do
    alter table(:contenu_associations) do
      remove :prompt
    end
  end
end
