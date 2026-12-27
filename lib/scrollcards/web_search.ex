defmodule Scrollcards.WebSearch do
  @moduledoc """
  Recherche web via l'API Tavily (search + extract), utilisée quand une demande
  n'a ni fichier ni lien : les N meilleures URLs servent à constituer la matière.

  Clé : variable d'env TAVILY_API_KEY, sinon ligne TAVILY_API_KEY=… du fichier .env
  du projet (non versionné) ou du fichier configuré (:tavily_env_file).
  """

  require Logger

  @endpoint "https://api.tavily.com/search"
  @max_results 8
  @take 4

  @doc "Renvoie {:ok, [%{url, title, content, published_date}]} ou {:error, reason}."
  def search(query, opts \\ []) when is_binary(query) do
    case api_key() do
      nil ->
        {:error, :missing_tavily_key}

      key ->
        body =
          %{
            query: query,
            max_results: Keyword.get(opts, :max_results, @max_results),
            search_depth: "basic"
          }
          |> maybe_put(:topic, Keyword.get(opts, :topic))
          |> maybe_put(:days, Keyword.get(opts, :days))

        case Req.post(@endpoint,
               json: body,
               headers: [{"authorization", "Bearer " <> key}],
               receive_timeout: 30_000,
               retry: false
             ) do
          {:ok, %Req.Response{status: 200, body: %{"results" => results}}}
          when is_list(results) ->
            {:ok, Enum.map(results, &normalize/1)}

          {:ok, %Req.Response{status: status, body: body}} ->
            Logger.warning("Tavily a répondu #{status}: #{inspect(body) |> String.slice(0, 300)}")
            {:error, {:tavily_status, status}}

          {:error, reason} ->
            {:error, {:tavily_error, reason}}
        end
    end
  end

  @doc "Renvoie les k premières URLs de la recherche."
  def search_urls(query, k \\ @take), do: do_search_urls(search(query), k)

  defp do_search_urls({:ok, results}, k) do
    urls =
      results
      |> Enum.map(& &1.url)
      |> Enum.reject(&(&1 in [nil, ""]))
      |> Enum.uniq()
      |> Enum.take(k)

    if urls == [], do: {:error, :no_results}, else: {:ok, urls}
  end

  defp do_search_urls({:error, reason}, _k), do: {:error, reason}

  defp normalize(r) do
    %{
      url: r["url"],
      title: r["title"],
      content: r["content"],
      published_date: r["published_date"]
    }
  end

  defp maybe_put(map, _key, nil), do: map
  defp maybe_put(map, key, value), do: Map.put(map, key, value)

  defp api_key do
    case System.get_env("TAVILY_API_KEY") do
      key when is_binary(key) and key != "" -> key
      _ -> key_from_env_file()
    end
  end

  defp key_from_env_file do
    file =
      Application.get_env(:scrollcards, :tavily_env_file, Path.join(File.cwd!(), ".env"))

    with true <- File.exists?(file),
         {:ok, body} <- File.read(file) do
      body
      |> String.split(["\n", "\r\n"], trim: true)
      |> Enum.find_value(fn line ->
        case String.split(String.trim(line), "=", parts: 2) do
          ["TAVILY_API_KEY", value] -> value |> String.trim() |> String.trim("\"")
          _ -> nil
        end
      end)
      |> case do
        "" -> nil
        key -> key
      end
    else
      _ -> nil
    end
  end

  def take_default, do: @take
end
