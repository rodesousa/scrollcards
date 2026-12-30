defmodule Scrollcards.Workers.Plan do
  @moduledoc """
  Job Oban (étape 1) : extrait la matière (ou réutilise celle de la pastille), demande
  le plan (titres ou questions) et crée les éléments en statut « en_cours » ; lance
  les premiers corps. Sert aussi à ajouter des questions à une pastille existante
  (inputs « more ») : les titres déjà présents sont exclus.
  """

  use Oban.Worker, queue: :llm, max_attempts: 2

  import Ecto.Query

  alias Scrollcards.{Content, Extraction, Generation, GenerationQueue, Repo, WebSearch}
  alias Scrollcards.Content.{Fiche, GenerationJob, Pastille}

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"job_id" => job_id}}) do
    job = Content.get_generation_job(job_id)
    {:ok, job} = Content.update_generation_job(job, %{status: "running"})
    pastille = Repo.get!(Pastille, job.pastille_id)

    inputs = job.inputs || %{}
    extracted = build_documents(inputs)

    {documents, inputs} =
      cond do
        extracted != [] ->
          {extracted, inputs}

        String.trim(job.prompt || "") != "" and web_search?(inputs) ->
          case web_documents(job.prompt) do
            {:ok, docs, sources} ->
              {merge_documents(stored_documents(pastille), docs),
               Map.put(inputs, "sources", sources)}

            {:error, _} ->
              {stored_documents(pastille), inputs}
          end

        stored_documents(pastille) != [] ->
          {stored_documents(pastille), inputs}

        true ->
          {[], inputs}
      end

    if documents != [] and inputs["sources"] != nil do
      {:ok, _} = Content.update_generation_job(job, %{inputs: inputs})
    end

    {:ok, pastille} = Content.update_pastille(pastille, %{documents: %{"list" => documents}})

    existing = existing_titles(pastille, job.kind)
    plan_kind = "plan_" <> job.kind

    gen_inputs = %{
      "documents" => documents,
      "existing" => existing,
      "conversation" => conversation(job, pastille)
    }

    case Generation.generate(plan_kind, job.prompt, gen_inputs) do
      {:ok, %{contenus: contenus, fiches: fiches}} ->
        items =
          case job.kind do
            "contenu" -> create_contenus(pastille, contenus, inputs, existing, documents)
            "fiches" -> create_fiches(pastille, fiches, inputs, existing, documents)
          end

        if items == [] do
          fail(job, pastille, "plan vide")
        else
          {:ok, _} = Content.update_pastille(pastille, %{status: "prete"})
          {:ok, _} = Content.update_generation_job(job, %{status: "done"})
          GenerationQueue.warm_up(Repo.get!(Pastille, pastille.id))
          broadcast(job.user_id, pastille.id)
          :ok
        end

      {:error, reason} ->
        fail(job, pastille, inspect(reason))
    end
  end

  ## Création des éléments

  defp create_contenus(pastille, contenus, inputs, existing, docs) do
    source_id = parse_contenu_id(inputs["source_contenu_id"])

    items =
      contenus
      |> Enum.map(fn item ->
        %{
          title: String.trim(to_string(item[:title] || item["title"])),
          source: item[:source] || item["source"]
        }
      end)
      |> Enum.reject(&(&1.title == ""))
      |> Enum.reject(&(String.downcase(&1.title) in existing))
      |> Enum.uniq_by(&String.downcase(&1.title))
      |> Enum.take(if(inputs["single"] == true, do: 1, else: GenerationQueue.max_items()))

    # Les nouveaux contenus sont placés avant les anciens (affichage du plus récent au plus vieux).
    base = Content.min_position_contenu(pastille.id) - length(items)

    items
    |> Enum.with_index(base)
    |> Enum.map(fn {item, i} ->
      title = if source_id, do: "Recherche associé: " <> item.title, else: item.title

      {:ok, contenu} =
        Content.create_contenu(
          pastille,
          %{
            title: title,
            position: i,
            body: "",
            status: "en_cours",
            source_url: doc_url(docs, item.source, first_link(inputs))
          }
        )

      if source_id do
        {:ok, _} =
          Content.create_contenu_association(%{
            source_contenu_id: source_id,
            cible_contenu_id: contenu.id,
            prompt: inputs["search_prompt"]
          })
      end

      contenu
    end)
  end

  defp parse_contenu_id(value) when is_integer(value), do: value

  defp parse_contenu_id(value) when is_binary(value) do
    case Integer.parse(value) do
      {id, _} -> id
      :error -> nil
    end
  end

  defp parse_contenu_id(_), do: nil

  defp create_fiches(pastille, fiches, inputs, existing, docs) do
    base = base_position(pastille.id, "fiche")

    fiches
    |> Enum.map(fn item ->
      %{
        question: String.trim(to_string(item[:question] || item["question"])),
        source: item[:source] || item["source"]
      }
    end)
    |> Enum.reject(&(&1.question == ""))
    |> Enum.reject(&(String.downcase(&1.question) in existing))
    |> Enum.uniq_by(&String.downcase(&1.question))
    |> Enum.take(GenerationQueue.max_items())
    |> Enum.with_index(base)
    |> Enum.map(fn {item, i} ->
      {:ok, fiche} =
        Content.create_fiche_plan(
          pastille,
          %{
            question: item.question,
            position: i,
            reponse: "",
            status: "en_cours",
            source_url: doc_url(docs, item.source, nil),
            source_contenu_id: inputs["contenu_id"]
          }
        )

      fiche
    end)
  end

  defp base_position(pastille_id, "fiche") do
    from(f in Fiche,
      where: f.pastille_id == ^pastille_id,
      select: coalesce(max(f.position), -1) + 1
    )
    |> Repo.one()
  end

  defp base_position(pastille_id, "contenu") do
    from(c in Scrollcards.Content.Contenu,
      where: c.pastille_id == ^pastille_id,
      select: coalesce(max(c.position), -1) + 1
    )
    |> Repo.one()
  end

  ## Recherche web (demande sans matière) : cadrage LLM → Tavily → k URLs → extraction

  @web_take 4
  @web_queries 3

  defp web_documents(prompt) do
    {queries, freshness} =
      case Generation.research(prompt) do
        {:ok, %{queries: queries, freshness: f}} when queries != [] -> {queries, f}
        _ -> {[String.trim(prompt)], "any"}
      end

    results =
      queries
      |> Enum.take(@web_queries)
      |> Enum.flat_map(fn q ->
        opts =
          case freshness do
            "any" -> []
            f -> [topic: "news", days: days_for(f)]
          end

        case WebSearch.search(q, opts) do
          {:ok, list} -> list
          {:error, _} -> []
        end
      end)
      |> Enum.reject(&(&1.url in [nil, ""]))
      |> Enum.uniq_by(& &1.url)
      |> sort_by_date(freshness)
      |> Enum.take(@web_take)

    docs =
      results
      |> Enum.map(fn r ->
        case Extraction.from_url(r.url) do
          {:ok, doc} ->
            %{
              title: doc.title || r.title,
              text: doc.text,
              url: r.url,
              date: r.published_date
            }

          {:error, _} ->
            %{title: r.title, text: "", url: r.url, date: r.published_date}
        end
      end)
      |> Enum.reject(&(&1.text in [nil, ""]))

    if docs == [] do
      {:error, :no_documents}
    else
      sources =
        Enum.map(docs, fn d ->
          %{"url" => d.url, "title" => d.title, "date" => d.date}
        end)

      {:ok, docs, sources}
    end
  end

  defp days_for("day"), do: 2
  defp days_for("week"), do: 7
  defp days_for("month"), do: 31
  defp days_for(_), do: 7

  defp sort_by_date(results, "any"), do: results

  defp sort_by_date(results, _freshness) do
    Enum.sort_by(results, &(&1.published_date || ""), :desc)
  end

  # URL du document d'index donné (attribution de source par le plan)
  defp doc_url(docs, source, fallback) do
    with i when is_integer(i) and i >= 0 <- source,
         %{} = doc <- Enum.at(docs, i),
         url when is_binary(url) and url != "" <- doc[:url] || doc["url"] do
      url
    else
      _ -> fallback
    end
  end

  # Recherche web : création initiale sans matière (comme avant), ou extension
  # lorsqu'elle est explicitement demandée via la case « Chercher sur le web ».
  defp web_search?(inputs) when is_map(inputs) do
    inputs["more"] != true or inputs["web"] == true
  end

  defp web_search?(_), do: true

  ## Titres déjà présents (à ne pas répéter)

  # Conversation de la pastille : tous les prompts des jobs de même kind, dans
  # l'ordre chronologique (prompt d'origine puis extensions), le job courant en
  # dernier. Sert à envoyer les demandes comme messages séparés au LLM.
  defp conversation(job, pastille) do
    previous =
      from(g in GenerationJob,
        where:
          g.pastille_id == ^pastille.id and g.kind == ^job.kind and g.id != ^job.id and
            g.status != "failed" and not is_nil(g.prompt),
        order_by: [asc: g.inserted_at, asc: g.id],
        select: g.prompt
      )
      |> Repo.all()

    (previous ++ [job.prompt])
    |> Enum.map(&String.trim(to_string(&1 || "")))
    |> Enum.reject(&(&1 == ""))
  end

  defp existing_titles(pastille, "fiches") do
    from(f in Fiche, where: f.pastille_id == ^pastille.id, select: f.question)
    |> Repo.all()
    |> Enum.map(&String.downcase(String.trim(&1)))
  end

  defp existing_titles(pastille, "contenu") do
    from(c in Scrollcards.Content.Contenu,
      where: c.pastille_id == ^pastille.id,
      select: c.title
    )
    |> Repo.all()
    |> Enum.map(&String.downcase(String.trim(&1 || "")))
  end

  ## Matière

  defp stored_documents(%Pastille{documents: %{"list" => docs}}) when is_list(docs), do: docs
  defp stored_documents(_), do: []

  defp merge_documents(old, new) do
    (new ++ old)
    |> Enum.uniq_by(fn d -> d[:url] || d["url"] || d[:title] || d["title"] end)
  end

  defp build_documents(inputs) do
    contenu_doc(inputs) ++ link_docs(inputs) ++ file_docs(inputs)
  end

  defp contenu_doc(%{"contenu_id" => contenu_id}) when not is_nil(contenu_id) do
    case Repo.get(Scrollcards.Content.Contenu, contenu_id) do
      nil -> []
      contenu -> [%{title: contenu.title, text: contenu.body, url: contenu.source_url}]
    end
  end

  defp contenu_doc(_), do: []

  defp link_docs(inputs) do
    inputs
    |> links()
    |> Enum.take(3)
    |> Enum.map(fn url ->
      case Extraction.from_url(url) do
        {:ok, doc} -> doc
        {:error, _} -> %{title: nil, text: "", url: url}
      end
    end)
  end

  defp file_docs(inputs) do
    (inputs["files"] || [])
    |> Enum.take(1)
    |> Enum.map(fn url ->
      case Extraction.from_file(local_upload_path(url)) do
        {:ok, doc} -> doc
        {:error, _} -> %{title: Path.basename(to_string(url)), text: "", url: nil}
      end
    end)
  end

  defp local_upload_path(url) do
    Path.join([:code.priv_dir(:scrollcards), "static", to_string(url)])
  end

  defp links(inputs) do
    case inputs["links"] do
      list when is_list(list) -> list
      string when is_binary(string) -> String.split(string, ~r/\s+/, trim: true)
      _ -> []
    end
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
  end

  defp first_link(inputs), do: inputs |> links() |> List.first()

  defp fail(job, pastille, message) do
    {:ok, _} = Content.update_generation_job(job, %{status: "failed", error: message})

    if pastille.status == "en_cours" do
      {:ok, _} = Content.update_pastille(pastille, %{status: "erreur"})
    end

    broadcast(job.user_id, pastille.id)
    {:cancel, message}
  end

  defp broadcast(user_id, pastille_id) do
    Phoenix.PubSub.broadcast(
      Scrollcards.PubSub,
      "user:#{user_id}",
      {:pastille_updated, pastille_id}
    )
  end
end
