defmodule Scrollcards.GenerationQueue do
  @moduledoc """
  File de génération en deux étapes (plan puis corps à la demande), avec plafonds.

  - plan : un job `Workers.Plan` (priorité haute)
  - corps : un job `Workers.Body` par élément, déclenché pour les 3 premiers puis
    à la demande quand la carte devient visible
  - plafond par user : au-delà de 3 jobs llm en vol, le job est planifié +15 s
  - clé unique (kind, id) : pas de double génération
  """

  import Ecto.Query

  alias Scrollcards.Content.{Contenu, Fiche, Pastille}
  alias Scrollcards.Repo
  alias Scrollcards.Workers.{Body, Plan}

  @max_items 10
  @prefetch 3
  @max_in_flight_per_user 3

  def max_items, do: @max_items
  def prefetch, do: @prefetch

  def enqueue_plan(job_id, user_id) do
    Plan.new(%{job_id: job_id, user_id: user_id}, priority: 0) |> Oban.insert()
  end

  @doc "Lance les premiers corps tout de suite après le plan."
  def warm_up(%Pastille{} = pastille) do
    items_of(pastille)
    |> Enum.filter(&(&1.status == "en_cours"))
    |> Enum.take(@prefetch)
    |> Enum.each(&enqueue_body(pastille, &1))
  end

  @doc "Demande le corps d'un élément au moment où l'utilisateur le voit (event need)."
  def request_body(%Pastille{} = pastille, "contenu", contenu_id) do
    contenu = Repo.get_by(Contenu, id: contenu_id, pastille_id: pastille.id)
    if contenu, do: enqueue_body(pastille, contenu)
  end

  def request_body(%Pastille{} = pastille, "fiche", fiche_id) do
    fiche = Repo.get_by(Fiche, id: fiche_id, pastille_id: pastille.id)
    if fiche, do: enqueue_body(pastille, fiche)
  end

  def request_body(_pastille, _kind, _id), do: :ok

  def enqueue_body(%Pastille{} = pastille, %Contenu{status: "en_cours"} = contenu) do
    insert_body(pastille, "contenu", contenu.id)
  end

  def enqueue_body(%Pastille{} = pastille, %Fiche{status: "en_cours"} = fiche) do
    insert_body(pastille, "fiche", fiche.id)
  end

  def enqueue_body(_pastille, _item), do: :ok

  defp insert_body(pastille, kind, id) do
    args = %{kind: kind, id: id, user_id: pastille.user_id}

    opts = [
      priority: 1,
      unique: [period: 3600, fields: [:args, :worker], keys: [:kind, :id]]
    ]

    opts =
      if in_flight(pastille.user_id) >= @max_in_flight_per_user do
        Keyword.put(opts, :scheduled_at, DateTime.add(DateTime.utc_now(), 15, :second))
      else
        opts
      end

    Body.new(args, opts) |> Oban.insert()
  end

  @doc """
  La carte a quitté l'écran : si son job de corps n'a pas encore commencé, on le retire.
  """
  def cancel_body(%Pastille{} = pastille, kind, id)
      when kind in ["contenu", "fiche"] and is_integer(id) do
    from(j in Oban.Job,
      where: j.worker == ^"Scrollcards.Workers.Body",
      where: j.queue == "llm",
      where: j.state in ["available", "scheduled"],
      where: fragment("? ->> 'kind' = ?", j.args, ^kind),
      where: fragment("? ->> 'id' = ?", j.args, ^to_string(id)),
      where: fragment("? ->> 'user_id' = ?", j.args, ^to_string(pastille.user_id))
    )
    |> Repo.delete_all()

    :ok
  end

  def cancel_body(_pastille, _kind, _id), do: :ok

  defp in_flight(user_id) do
    from(j in Oban.Job,
      where: j.queue == "llm",
      where: j.state in ["available", "executing", "scheduled", "retryable"],
      where: fragment("? ->> 'user_id' = ?", j.args, ^to_string(user_id)),
      select: count(j.id)
    )
    |> Repo.one()
  end

  defp items_of(%Pastille{id: id}) do
    contenus =
      from(c in Contenu, where: c.pastille_id == ^id, order_by: [asc: c.position, asc: c.id])
      |> Repo.all()

    fiches =
      from(f in Fiche, where: f.pastille_id == ^id, order_by: [asc: f.position, asc: f.id])
      |> Repo.all()

    contenus ++ fiches
  end
end
