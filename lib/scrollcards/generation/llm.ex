defmodule Scrollcards.Generation.LLM do
  @moduledoc """
  Génération par appel LLM direct (ReqLLM, endpoint OpenAI-compatible Nous).

  Deux étapes :
  - `plan_contenu` : liste de titres ; `plan_fiches` : liste de questions ;
  - `body_contenu` : corps d'un titre ; `body_fiche` : réponse d'une question.
  Le nombre d'éléments du plan est choisi par le modèle (borné par le worker).
  """

  @behaviour Scrollcards.Generation

  @timeout_ms 180_000
  @plan_rule "Nombre d'éléments : suis strictement la dernière demande. Si elle demande explicitement un nombre (par exemple « encore 10 autres »), produis exactement ce nombre. Si elle formule un ajout au singulier (par exemple « ajoute hurry up »), produis exactement 1 élément. Sinon, entre 1 et 10 selon la matière."

  @impl true
  def generate(kind, prompt, inputs) do
    full = build_messages(kind, prompt, inputs)

    case run_llm(full) do
      {:ok, text} -> parse(kind, text)
      {:error, reason} -> {:error, reason}
    end
  end

  @impl true
  def research(prompt) do
    case run_llm(build_prompt("recherche", prompt, %{})) do
      {:ok, text} -> parse_research(text)
      {:error, reason} -> {:error, reason}
    end
  end

  ## Prompts

  # Extension d'une pastille (conversation de plusieurs prompts) : on envoie un
  # message système (règles + matière + éléments déjà présents) suivi d'un message
  # utilisateur par demande, dans l'ordre, au lieu de concaténer les consignes.
  @doc false
  def build_messages(kind, prompt, inputs) when kind in ["plan_fiches", "plan_contenu"] do
    conversation = conversation(inputs)

    if length(conversation) > 1 do
      [ReqLLM.Context.text(:system, plan_system(kind, inputs))] ++
        Enum.map(conversation, &ReqLLM.Context.text(:user, &1))
    else
      build_prompt(kind, prompt, inputs)
    end
  end

  @doc false
  def build_messages(kind, prompt, inputs), do: build_prompt(kind, prompt, inputs)

  defp conversation(inputs) when is_map(inputs) do
    case inputs["conversation"] do
      list when is_list(list) ->
        list
        |> Enum.map(&String.trim(to_string(&1 || "")))
        |> Enum.reject(&(&1 == ""))

      _ ->
        []
    end
  end

  defp conversation(_), do: []

  defp plan_system("plan_fiches", inputs) do
    """
    Tu es un générateur de fiches de révision en français.

    Matière :
    #{matiere(inputs)}
    #{existant(inputs)}
    On te donne ci-dessous la conversation des demandes successives de l'utilisateur
    pour cette pastille. La dernière demande est l'extension à traiter maintenant :
    tiens compte des demandes précédentes et décide des nouvelles questions à poser
    pour y répondre, une par notion utile, formulées seules (une seule idée par
    question), sans répéter les questions déjà présentes.
    #{@plan_rule}
    Ajoute pour chaque question le numéro du document de la matière dont elle découle
    (0 pour le premier [doc 0], etc.).

    Réponds UNIQUEMENT par un tableau JSON valide, sans texte autour, sans Markdown :
    [{"question": "...", "source": 0}]
    """
  end

  defp plan_system("plan_contenu", inputs) do
    """
    Tu es un planificateur de contenus pédagogiques en français.

    Matière :
    #{matiere(inputs)}
    #{existant(inputs)}
    On te donne ci-dessous la conversation des demandes successives de l'utilisateur
    pour cette pastille. La dernière demande est l'extension à traiter maintenant :
    tiens compte des demandes précédentes et décide des nouveaux titres de contenus
    à rédiger, un par partie utile de la matière, sans répéter les éléments déjà
    présents.
    #{@plan_rule}
    Ajoute pour chaque titre le numéro du document de la matière dont il découle
    (0 pour le premier [doc 0], etc.).

    Réponds UNIQUEMENT par un tableau JSON valide, sans texte autour, sans Markdown :
    [{"title": "...", "source": 0}]
    """
  end

  defp build_prompt("recherche", prompt, _inputs) do
    """
    Tu prépares une recherche web pour documenter la demande suivante.

    Demande : #{consigne(prompt)}

    Produis :
    - queries : 1 à 3 requêtes de recherche courtes (2 à 6 mots chacune, la
      formulation la plus efficace pour un moteur de recherche), pas la demande recopiée ;
    - freshness : day (actualité des dernières 24 h), week (actualité des 7 derniers
      jours), month (actualité du dernier mois) ou any (sujet général / atemporel).
      Choisis day/week/month dès que la demande parle d'actualité, de « news », de
      « en ce moment », de « dernière », sinon any.

    Réponds UNIQUEMENT par un objet JSON valide, sans texte autour, sans Markdown :
    {"queries": ["...", "..."], "freshness": "week"}
    """
  end

  defp build_prompt("plan_contenu", prompt, inputs) do
    """
    Tu es un planificateur de contenus pédagogiques en français.

    Consigne de l'utilisateur : #{consigne(prompt)}

    Matière :
    #{matiere(inputs)}

    Décide du plan : des titres de contenus à rédiger, un par partie utile de la matière.
    #{@plan_rule}
    Ajoute pour chaque titre le numéro du document de la matière dont il découle
    (0 pour le premier [doc 0], etc.).

    Réponds UNIQUEMENT par un tableau JSON valide, sans texte autour, sans Markdown :
    [{"title": "...", "source": 0}]
    """
  end

  defp build_prompt("body_contenu", prompt, inputs) do
    """
    Tu es un rédacteur de contenus pédagogiques en français.

    Consigne de l'utilisateur : #{consigne(prompt)}

    Matière :
    #{matiere(inputs)}

    Titre à traiter : #{inputs["title"]}

    Rédige le contenu de ce titre (120 à 200 mots), fidèle à la matière.
    Réponds UNIQUEMENT par un tableau JSON valide, sans texte autour, sans Markdown :
    [{"body": "..."}]
    """
  end

  defp build_prompt("plan_fiches", prompt, inputs) do
    """
    Tu es un générateur de fiches de révision en français.

    Consigne de l'utilisateur : #{consigne(prompt)}

    Matière :
    #{matiere(inputs)}
    #{existant(inputs)}
    Décide des questions à poser : une par notion utile de la matière, formulée seul
    (une seul idée par question).
    #{@plan_rule}
    Ajoute pour chaque question le numéro du document de la matière dont elle découle
    (0 pour le premier [doc 0], etc.).

    Réponds UNIQUEMENT par un tableau JSON valide, sans texte autour, sans Markdown :
    [{"question": "...", "source": 0}]
    """
  end

  defp build_prompt("body_fiche", prompt, inputs) do
    """
    Tu es un générateur de fiches de révision en français.

    Consigne de l'utilisateur : #{consigne(prompt)}

    Matière :
    #{matiere(inputs)}

    Question : #{inputs["question"]}

    Donne la réponse à cette question, exacte, concrète et rédigée en phrases complètes,
    d'après la matière.

    Réponds UNIQUEMENT par un tableau JSON valide, sans texte autour, sans Markdown :
    [{"reponse": "..."}]
    """
  end

  defp build_prompt("figure_fiche", prompt, inputs) do
    """
    Tu es un illustrateur de fiches de révision. Dessine un schéma SVG expliquant la
    fiche ci-dessous.

    Consigne de l'utilisateur : #{consigne(prompt)}

    Question : #{inputs["question"]}

    Réponse : #{inputs["reponse"]}

    Contraintes : viewBox="0 0 800 800" (format carré, la figure doit remplir tout le
    cadre), fond transparent (la figure s'affiche sur fond sombre) → texte clair (#e5e7eb),
    formes et accents contrastés, jamais de texte sombre ; tailles de police généreuses
    (titres 28-34, corps 18-22), 4 blocs maximum, au plus 15 mots par bloc, formes, flèches
    et textes courts, pas de script, pas d'image externe, pas de lien.

    Réponds UNIQUEMENT par un objet JSON valide, sans texte autour, sans Markdown :
    {"svg": "<svg ...>...</svg>"}
    """
  end

  defp build_prompt(_kind, prompt, _inputs), do: consigne(prompt)

  defp existant(inputs) do
    case inputs["existing"] do
      list when is_list(list) and list != [] ->
        "\nTitres/questions déjà présents dans la pastille (ne les répète pas, propose des éléments différents) :\n" <>
          Enum.map_join(list, "\n", &"- #{&1}") <> "\n"

      _ ->
        ""
    end
  end

  defp consigne(prompt) do
    case String.trim(prompt || "") do
      "" -> "(aucune consigne particulière : pars de la matière fournie)"
      text -> text
    end
  end

  defp matiere(inputs) when is_map(inputs) do
    documents = Map.get(inputs, "documents") || []

    docs =
      documents
      |> Enum.with_index()
      |> Enum.map(fn {doc, i} ->
        title = doc[:title] || doc["title"]
        text = doc[:text] || doc["text"]
        date = doc[:date] || doc["date"]

        if text in [nil, ""] do
          ""
        else
          header = "[doc #{i}]" <> if(date not in [nil, ""], do: " (date : #{date})", else: "")
          header <> " ### #{title}\n#{text}"
        end
      end)
      |> Enum.reject(&(&1 == ""))
      |> Enum.join("\n\n")

    case docs do
      "" -> "(aucune matière extraite)"
      text -> String.slice(text, 0, 12_000)
    end
  end

  ## Parsing de la recherche
  defp parse_research(text) do
    text = to_string(text)

    with {start, _} when is_integer(start) <- :binary.match(text, "{"),
         {stop, _} when is_integer(stop) <- last_match(text, "}"),
         chunk = binary_part(text, start, stop - start + 1),
         {:ok, %{} = obj} <- Jason.decode(chunk) do
      queries =
        (obj["queries"] || [])
        |> Enum.map(&String.trim(to_string(&1)))
        |> Enum.reject(&(&1 == ""))
        |> Enum.take(3)

      freshness = if obj["freshness"] in ~w(day week month any), do: obj["freshness"], else: "any"

      if queries == [],
        do: {:error, :no_queries},
        else: {:ok, %{queries: queries, freshness: freshness}}
    else
      _ -> {:error, :invalid_research_json}
    end
  end

  ## Appel LLM (ReqLLM)

  defp run_llm(prompt) do
    with {:ok, model} <- model_spec(),
         {:ok, api_key} <- api_key() do
      try do
        case ReqLLM.generate_text(model, prompt, api_key: api_key, receive_timeout: @timeout_ms) do
          {:ok, response} -> {:ok, ReqLLM.Response.text(response) || ""}
          {:error, error} -> {:error, error}
        end
      rescue
        e -> {:error, {:llm_error, Exception.message(e)}}
      end
    end
  end

  defp model_spec do
    model_id =
      Application.get_env(:scrollcards, :generation_model, "deepseek/deepseek-v4.1-flash-1214")

    with {:ok, base_url} <- base_url() do
      {:ok, %{provider: :openai, id: model_id, base_url: base_url}}
    end
  end

  defp api_key do
    case System.get_env("NOUS_API_KEY") do
      key when is_binary(key) and key != "" -> {:ok, key}
      _ -> auth_field(["providers", "nous", "agent_key"], "agent_key")
    end
  end

  defp base_url do
    case System.get_env("NOUS_BASE_URL") do
      url when is_binary(url) and url != "" -> {:ok, url}
      _ -> auth_field(["providers", "nous", "inference_base_url"], "inference_base_url")
    end
  end

  defp auth_field(path, label) do
    file = Application.get_env(:scrollcards, :nous_auth_file, Path.expand("~/.hermes/auth.json"))

    with true <- File.exists?(file),
         {:ok, body} <- File.read(file),
         {:ok, data} <- Jason.decode(body) do
      value = get_in(data, path)

      case value do
        v when is_binary(v) and v != "" -> {:ok, v}
        _ -> {:error, {:missing_credential, label}}
      end
    else
      _ -> {:error, {:missing_credential, label}}
    end
  end

  ## Parsing

  defp parse("plan_contenu", text) do
    with {:ok, list} <- extract_json_array(text),
         {:ok, items} <- collect_items(list, "title") do
      {:ok, %{contenus: items, fiches: []}}
    end
  end

  defp parse("body_contenu", text) do
    with {:ok, list} <- extract_json_array(text),
         {:ok, bodies} <- collect(list, "body") do
      svg =
        list
        |> Enum.find_value(fn item ->
          case item["svg"] do
            v when is_binary(v) and v != "" -> v
            _ -> nil
          end
        end)

      {:ok, %{contenus: [%{body: List.first(bodies), svg: svg}], fiches: []}}
    end
  end

  defp parse("plan_fiches", text) do
    with {:ok, list} <- extract_json_array(text),
         {:ok, items} <- collect_items(list, "question") do
      {:ok, %{contenus: [], fiches: items}}
    end
  end

  defp parse("body_fiche", text) do
    with {:ok, list} <- extract_json_array(text),
         {:ok, reponses} <- collect(list, "reponse") do
      svg =
        list
        |> Enum.find_value(fn item ->
          case item["svg"] do
            v when is_binary(v) and v != "" -> v
            _ -> nil
          end
        end)

      {:ok, %{contenus: [], fiches: [%{reponse: List.first(reponses), svg: svg}]}}
    end
  end

  defp parse("figure_fiche", text) do
    text = to_string(text)

    with {start, _} when is_integer(start) <- :binary.match(text, "{"),
         {stop, _} when is_integer(stop) <- last_match(text, "}"),
         chunk = binary_part(text, start, stop - start + 1),
         {:ok, %{"svg" => svg}} when is_binary(svg) <- Jason.decode(chunk) do
      {:ok, %{contenus: [], fiches: [%{svg: svg}]}}
    else
      _ -> {:error, :invalid_figure_json}
    end
  end

  defp parse(_kind, _text), do: {:error, :unsupported_kind}

  # Variante conservant l'index de source fourni par le modèle.
  defp collect_items(list, key) do
    items =
      list
      |> Enum.filter(&(is_map(&1) and is_binary(&1[key])))
      |> Enum.map(fn item ->
        text = item[key] |> String.trim()

        source =
          case item["source"] do
            n when is_integer(n) and n >= 0 -> n
            n when is_binary(n) -> elem(Integer.parse(n), 0)
            _ -> nil
          end

        Map.put(%{source: source}, key_atom(key), text)
      end)
      |> Enum.reject(&(Map.get(&1, key_atom(key)) == ""))

    if items == [], do: {:error, {:no_items, key}}, else: {:ok, items}
  end

  defp key_atom("title"), do: :title
  defp key_atom("question"), do: :question

  defp collect(list, key) do
    values =
      list
      |> Enum.filter(&(is_map(&1) and is_binary(&1[key])))
      |> Enum.map(&String.trim(&1[key]))
      |> Enum.reject(&(&1 == ""))

    if values == [], do: {:error, {:no_items, key}}, else: {:ok, values}
  end

  defp extract_json_array(text) do
    text = to_string(text)

    with {start, _} when is_integer(start) <- :binary.match(text, "["),
         {stop, _} when is_integer(stop) <- last_match(text, "]") do
      chunk = binary_part(text, start, stop - start + 1)

      case Jason.decode(chunk) do
        {:ok, list} when is_list(list) -> {:ok, list}
        _ -> {:error, {:invalid_json, String.slice(chunk, 0, 200)}}
      end
    else
      _ -> {:error, :no_json_found}
    end
  end

  defp last_match(text, pattern) do
    case :binary.matches(text, pattern) do
      [] -> :nomatch
      matches -> List.last(matches)
    end
  end
end
