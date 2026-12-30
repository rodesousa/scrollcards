defmodule Scrollcards.Repo.Migrations.NormalizeContenuPositions do
  use Ecto.Migration

  # Renumérote les positions des contenus pour un affichage du plus récent au
  # plus vieux : flux triés par date de publication, contenus générés triés par
  # lot de génération (le plus récent d'abord) en gardant l'ordre interne du lot.
  def up do
    execute("""
    with ranked as (
      select c.id,
             row_number() over (
               partition by c.pastille_id
               order by c.published_at desc nulls last, c.position asc, c.id asc
             ) - 1 as new_position
      from contenus c
      join pastilles p on p.id = c.pastille_id
      where p.kind = 'flux'
    )
    update contenus c
    set position = r.new_position
    from ranked r
    where c.id = r.id
    """)

    execute("""
    with ranked as (
      select c.id,
             row_number() over (
               partition by c.pastille_id
               order by date_trunc('second', c.inserted_at) desc, c.position asc, c.id asc
             ) - 1 as new_position
      from contenus c
      join pastilles p on p.id = c.pastille_id
      where p.kind != 'flux'
    )
    update contenus c
    set position = r.new_position
    from ranked r
    where c.id = r.id
    """)
  end

  def down do
    :ok
  end
end
