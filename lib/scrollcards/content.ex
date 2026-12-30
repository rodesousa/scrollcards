defmodule Scrollcards.Content do
  import Ecto.Query

  alias Scrollcards.Repo

  alias Scrollcards.Content.{
    Pastille,
    Contenu,
    Fiche,
    FicheState,
    ReviewLog,
    GenerationJob,
    ContenuAssociation
  }

  alias Scrollcards.Content.{Media, FicheMedia}

  ## Pastilles

  def list_pastilles(user_id) do
    from(p in Pastille,
      where: p.user_id == ^user_id and is_nil(p.archived_at),
      order_by: [asc: p.position, asc: p.id]
    )
    |> Repo.all()
  end

  def archive_pastille(%Pastille{} = pastille) do
    pastille
    |> Pastille.changeset(%{archived_at: DateTime.utc_now()})
    |> Repo.update()
  end

  def latest_job(pastille_id) do
    from(j in GenerationJob,
      where: j.pastille_id == ^pastille_id,
      order_by: [desc: j.id],
      limit: 1
    )
    |> Repo.one()
  end

  def original_job(pastille_id) do
    from(j in GenerationJob,
      where: j.pastille_id == ^pastille_id and not is_nil(j.prompt) and j.prompt != "",
      order_by: [asc: j.id],
      limit: 1
    )
    |> Repo.one()
  end

  def job_inputs(pastille_id) do
    from(j in GenerationJob,
      where: j.pastille_id == ^pastille_id,
      select: j.inputs
    )
    |> Repo.all()
  end

  def fiches_count(pastille_id) do
    from(f in Fiche, where: f.pastille_id == ^pastille_id, select: count(f.id))
    |> Repo.one()
  end

  def get_pastille!(user_id, id) do
    Repo.one!(
      from p in Pastille,
        where: p.id == ^id and p.user_id == ^user_id
    )
  end

  def create_pastille(%{id: user_id}, attrs) do
    next_position =
      from(p in Pastille, where: p.user_id == ^user_id, select: coalesce(max(p.position), -1) + 1)
      |> Repo.one()

    attrs = maybe_generate_avatar(attrs)

    %Pastille{user_id: user_id}
    |> Pastille.changeset(attrs |> Map.put(:position, next_position))
    |> Repo.insert()
  end

  # Les pastilles non-flux reçoivent un identicon généré à la création
  # (les flux ont l'avatar/logo de leur source).
  defp maybe_generate_avatar(attrs) do
    kind = Map.get(attrs, :kind) || Map.get(attrs, "kind")
    avatar = Map.get(attrs, :avatar_url) || Map.get(attrs, "avatar_url")

    if kind != "flux" and avatar in [nil, ""] do
      Map.put(attrs, :avatar_url, Scrollcards.Avatar.random())
    else
      attrs
    end
  end

  def update_pastille(%Pastille{} = pastille, attrs) do
    pastille
    |> Pastille.changeset(attrs)
    |> Repo.update()
  end

  ## Contenus

  def max_position_contenu(pastille_id) do
    from(c in Contenu,
      where: c.pastille_id == ^pastille_id,
      select: coalesce(max(c.position), -1) + 1
    )
    |> Repo.one()
  end

  def min_position_contenu(pastille_id) do
    from(c in Contenu,
      where: c.pastille_id == ^pastille_id,
      select: coalesce(min(c.position), 0)
    )
    |> Repo.one()
  end

  def list_contenus(pastille_id, opts \\ []) do
    from(c in Contenu,
      where: c.pastille_id == ^pastille_id,
      order_by: [asc: c.position, asc: c.id],
      preload: [:figure_media]
    )
    |> maybe_limit(opts[:limit])
    |> maybe_offset(opts[:offset])
    |> Repo.all()
  end

  def count_contenus(pastille_id) do
    from(c in Contenu, where: c.pastille_id == ^pastille_id)
    |> Repo.aggregate(:count)
  end

  defp maybe_limit(query, nil), do: query
  defp maybe_limit(query, limit), do: limit(query, ^limit)

  defp maybe_offset(query, nil), do: query
  defp maybe_offset(query, offset), do: offset(query, ^offset)

  def get_contenu!(pastille_id, id) do
    Repo.get_by!(Contenu, id: id, pastille_id: pastille_id)
  end

  def get_contenu!(id), do: Repo.get!(Contenu, id)

  def delete_contenu(%Contenu{} = contenu), do: Repo.delete(contenu)

  def get_contenu(pastille_id, id) do
    Repo.get_by(Contenu, id: id, pastille_id: pastille_id)
  end

  def create_contenu_association(attrs) do
    %ContenuAssociation{}
    |> ContenuAssociation.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Pour chaque contenu source d'une pastille, la liste de ses recherches web
  associées (de la plus récente à la plus ancienne). Chaque entrée est une map
  `%{status: :pending | :ready, prompt: ..., cible_id: id | nil, at: inserted_at}`.
  """
  def search_states(pastille_id) do
    assoc_entries =
      from(a in ContenuAssociation,
        join: c in Contenu,
        on: c.id == a.cible_contenu_id,
        where: c.pastille_id == ^pastille_id,
        order_by: [desc: a.id],
        select:
          {a.source_contenu_id,
           %{
             cible_id: c.id,
             cible_status: c.status,
             prompt: a.prompt,
             at: a.inserted_at
           }}
      )
      |> Repo.all()
      |> Enum.map(fn {source_id, entry} ->
        status = if entry.cible_status == "prete", do: :ready, else: :pending

        {source_id,
         %{
           status: status,
           cible_id: entry.cible_id,
           prompt: entry.prompt,
           at: entry.at
         }}
      end)

    pending_job_entries =
      from(j in GenerationJob,
        where:
          j.pastille_id == ^pastille_id and j.kind == "contenu" and
            j.status in ["queued", "running"],
        where: fragment("?->>'source_contenu_id' IS NOT NULL", j.inputs),
        order_by: [desc: j.id],
        select:
          {fragment("?->>'source_contenu_id'", j.inputs),
           %{
             prompt: fragment("?->>'search_prompt'", j.inputs),
             at: j.inserted_at
           }}
      )
      |> Repo.all()
      |> Enum.flat_map(fn {source_value, entry} ->
        case Integer.parse(to_string(source_value)) do
          {source_id, _} ->
            [{source_id, %{status: :pending, cible_id: nil, prompt: entry.prompt, at: entry.at}}]

          :error ->
            []
        end
      end)

    (assoc_entries ++ pending_job_entries)
    |> Enum.group_by(fn {source_id, _} -> source_id end, fn {_, entry} -> entry end)
    |> Map.new(fn {source_id, entries} ->
      {source_id, Enum.sort_by(entries, &entry_timestamp/1, :desc)}
    end)
  end

  defp entry_timestamp(%{at: %DateTime{} = at}), do: DateTime.to_unix(at, :microsecond)

  defp entry_timestamp(%{at: %NaiveDateTime{} = at}),
    do: NaiveDateTime.diff(at, ~N[1970-01-01 00:00:00], :microsecond)

  defp entry_timestamp(_), do: 0

  @doc "Position (0-based) d'un contenu dans sa pastille, selon l'ordre d'affichage."
  def contenu_index(pastille_id, contenu_id) do
    ids =
      from(c in Contenu,
        where: c.pastille_id == ^pastille_id,
        order_by: [asc: c.position, asc: c.id],
        select: c.id
      )
      |> Repo.all()

    Enum.find_index(ids, &(&1 == contenu_id))
  end

  @doc "Pour chaque contenu cible, le contenu source qui est à sa provenance."
  def contenu_provenances(pastille_id) do
    from(a in ContenuAssociation,
      join: c in Contenu,
      on: c.id == a.cible_contenu_id,
      join: s in Contenu,
      on: s.id == a.source_contenu_id,
      where: c.pastille_id == ^pastille_id,
      order_by: [asc: a.id],
      select: {a.cible_contenu_id, %{id: s.id, title: s.title, prompt: a.prompt}}
    )
    |> Repo.all()
    |> Map.new()
  end

  def list_fiches(pastille_id) do
    from(f in Fiche,
      where: f.pastille_id == ^pastille_id,
      order_by: [asc: f.position, asc: f.id]
    )
    |> Repo.all()
  end

  def delete_fiche(%Fiche{} = fiche), do: Repo.delete(fiche)

  defp media_dir, do: Path.join([:code.priv_dir(:scrollcards), "static", "media"])

  @doc """
  Stocke un média content-addressed (sha256) : la ligne `media` + le fichier sur
  disque `priv/static/media/<sha>.<ext>`. Idempotent sur le sha.
  """
  def store_media(%{content: content, mime: mime, origin: origin}) when is_binary(content) do
    sha = Base.encode16(:crypto.hash(:sha256, content), case: :lower)
    ext = media_ext(mime)
    File.mkdir_p!(media_dir())
    path = Path.join(media_dir(), sha <> "." <> ext)
    unless File.exists?(path), do: File.write!(path, content)

    case Repo.get_by(Media, sha256: sha) do
      %Media{} = media ->
        {:ok, media}

      nil ->
        %Media{}
        |> Media.changeset(%{
          sha256: sha,
          mime: mime,
          bytes: byte_size(content),
          origin: origin
        })
        |> Repo.insert()
    end
  end

  def media_ext("image/svg+xml"), do: "svg"
  def media_ext("image/png"), do: "png"
  def media_ext("image/webp"), do: "webp"
  def media_ext("image/jpeg"), do: "jpg"
  def media_ext(_), do: "bin"

  def media_url(%Media{sha256: sha, mime: mime}) do
    "/media/" <> sha <> "." <> media_ext(mime)
  end

  def attach_fiche_media(%Fiche{} = fiche, %Media{} = media, side, caption \\ nil) do
    %FicheMedia{}
    |> FicheMedia.changeset(%{
      fiche_id: fiche.id,
      media_id: media.id,
      side: side,
      position: 0,
      caption: caption
    })
    |> Repo.insert()
  end

  def fiche_media(fiche_id, side \\ nil) do
    from(fm in FicheMedia,
      where: fm.fiche_id == ^fiche_id,
      order_by: [asc: fm.position, asc: fm.id],
      preload: [:media]
    )
    |> then(fn q -> if side, do: from(f in q, where: f.side == ^side), else: q end)
    |> Repo.all()
  end

  def has_fiche_media?(fiche_id) do
    from(fm in FicheMedia, where: fm.fiche_id == ^fiche_id, select: count(fm.id)) |> Repo.one() >
      0
  end

  def update_contenu(%Contenu{} = contenu, attrs) do
    contenu
    |> Contenu.changeset(attrs)
    |> Repo.update()
  end

  def create_contenu(%Pastille{id: pastille_id}, attrs) do
    %Contenu{pastille_id: pastille_id}
    |> Contenu.changeset(attrs)
    |> Repo.insert()
  end

  ## Fiches

  def create_fiche(%Pastille{id: pastille_id}, attrs) do
    Repo.transaction(fn ->
      fiche =
        %Fiche{pastille_id: pastille_id}
        |> Fiche.changeset(attrs)
        |> Repo.insert!()

      %FicheState{}
      |> FicheState.changeset(%{
        fiche_id: fiche.id,
        state: "learning",
        step: 0,
        due_at: DateTime.utc_now()
      })
      |> Repo.insert!()

      fiche
    end)
  end

  @doc "Fiche d'un plan : sans état FSRS tant que la réponse n'est pas générée."
  def create_fiche_plan(%Pastille{id: pastille_id}, attrs) do
    %Fiche{pastille_id: pastille_id}
    |> Fiche.changeset(attrs)
    |> Repo.insert()
  end

  def get_fiche!(id), do: Repo.get!(Fiche, id)

  def get_fiche_by_pastille!(pastille_id, id) do
    Repo.get_by!(Fiche, id: id, pastille_id: pastille_id)
  end

  def update_fiche(%Fiche{} = fiche, attrs) do
    fiche
    |> Fiche.changeset(attrs)
    |> Repo.update()
  end

  def ensure_fiche_state(%Fiche{} = fiche) do
    case Repo.get_by(FicheState, fiche_id: fiche.id) do
      nil ->
        %FicheState{}
        |> FicheState.changeset(%{
          fiche_id: fiche.id,
          state: "learning",
          step: 0,
          due_at: DateTime.utc_now()
        })
        |> Repo.insert()

      state ->
        {:ok, state}
    end
  end

  def pending_fiches_count(pastille_id) do
    from(f in Fiche,
      where: f.pastille_id == ^pastille_id and f.status == "en_cours",
      select: count(f.id)
    )
    |> Repo.one()
  end

  def next_pending_fiche(pastille_id) do
    from(f in Fiche,
      where: f.pastille_id == ^pastille_id and f.status == "en_cours",
      order_by: [asc: f.position, asc: f.id],
      limit: 1
    )
    |> Repo.one()
  end

  def latest_prompt(pastille_id) do
    from(j in GenerationJob,
      where: j.pastille_id == ^pastille_id,
      order_by: [desc: j.id],
      limit: 1,
      select: j.prompt
    )
    |> Repo.one()
  end

  def due_count(pastille_id) do
    now = DateTime.utc_now()

    from(f in Fiche,
      join: s in assoc(f, :state),
      where: f.pastille_id == ^pastille_id and s.due_at <= ^now,
      select: count(f.id)
    )
    |> Repo.one()
  end

  def due_fiches(pastille_id, limit \\ 5) do
    now = DateTime.utc_now()

    from(f in Fiche,
      join: s in assoc(f, :state),
      where: f.pastille_id == ^pastille_id and s.due_at <= ^now,
      order_by: [asc: s.due_at, asc: f.id],
      limit: ^limit,
      preload: [:state, fiche_media: :media]
    )
    |> Repo.all()
  end

  @doc "Applique une note FSRS (again|hard|good|easy) à une fiche, persiste l'état et le log."
  def rate_fiche(%Fiche{} = fiche, rating) when rating in [:again, :hard, :good, :easy] do
    state = Repo.get_by!(FicheState, fiche_id: fiche.id)

    fsrs_card = %Fsrs.Card{
      card_id: fiche.id,
      state: state_atom(state.state),
      step: state.step,
      stability: state.stability,
      difficulty: state.difficulty,
      due: state.due_at,
      last_review: state.last_review_at
    }

    scheduler = Fsrs.new_scheduler(enable_fuzzing: false)
    {updated, _log} = Fsrs.review_card(scheduler, fsrs_card, rating)

    Repo.transaction(fn ->
      lapses =
        if rating == :again and state.state == "review", do: state.lapses + 1, else: state.lapses

      updated_state =
        state
        |> FicheState.changeset(%{
          state: to_string(updated.state),
          step: updated.step,
          stability: updated.stability,
          difficulty: updated.difficulty,
          due_at: updated.due,
          last_review_at: updated.last_review,
          reps: state.reps + 1,
          lapses: lapses
        })
        |> Repo.update!()

      %ReviewLog{}
      |> ReviewLog.changeset(%{
        fiche_id: fiche.id,
        rating: to_string(rating),
        reviewed_at: DateTime.utc_now(),
        state_before: state.state,
        state_after: updated_state.state,
        due_before: state.due_at,
        due_after: updated_state.due_at,
        stability_after: updated_state.stability,
        difficulty_after: updated_state.difficulty
      })
      |> Repo.insert!()

      updated_state
    end)
  end

  ## Jobs de génération

  def create_generation_job(attrs) do
    %GenerationJob{}
    |> GenerationJob.changeset(attrs)
    |> Repo.insert()
  end

  def get_generation_job(id), do: Repo.get!(GenerationJob, id)

  def update_generation_job(%GenerationJob{} = job, attrs) do
    job
    |> GenerationJob.changeset(attrs)
    |> Repo.update()
  end

  defp state_atom("learning"), do: :learning
  defp state_atom("review"), do: :review
  defp state_atom("relearning"), do: :relearning
end
