defmodule Scrollcards.Workers.RefreshFlux do
  @moduledoc """
  Job Oban planifié (cron quotidien) : enfile un `FetchFlux` par pastille de type
  « flux » non archivée. Le fetch lui-même est incrémental (seuls les nouveaux liens
  sont créés).
  """

  use Oban.Worker, queue: :default, max_attempts: 1

  import Ecto.Query

  alias Scrollcards.Content.Pastille
  alias Scrollcards.Repo
  alias Scrollcards.Workers.FetchFlux

  @impl Oban.Worker
  def perform(%Oban.Job{}) do
    pastilles =
      from(p in Pastille,
        where: p.kind == "flux" and is_nil(p.archived_at) and is_nil(p.status) == false
      )
      |> Repo.all()

    pastilles
    |> Enum.reject(&(&1.status == "erreur"))
    |> Enum.each(fn pastille ->
      %{pastille_id: pastille.id}
      |> FetchFlux.new()
      |> Oban.insert()
    end)

    :ok
  end
end
