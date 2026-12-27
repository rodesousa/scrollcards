defmodule Scrollcards.Extraction do
  @moduledoc """
  Extrait le texte d'une matière : page web (HTTP) ou fichier local (PDF, texte, markdown).
  """

  @max_chars 12_000

  @spec from_url(String.t()) ::
          {:ok, %{title: String.t(), text: String.t(), url: String.t()}} | {:error, term()}
  def from_url(url) when is_binary(url) do
    case Req.get(url,
           decode_body: false,
           retry: false,
           receive_timeout: 20_000,
           max_redirects: 5,
           headers: [{"user-agent", "Mozilla/5.0 (compatible; scrollcards/0.1)"}]
         ) do
      {:ok, %Req.Response{status: 200, body: body}} ->
        html_to_text(url, body)

      {:ok, %Req.Response{status: status}} ->
        {:error, {:http_status, status}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  def from_url(_), do: {:error, :invalid_url}

  @spec from_file(String.t()) :: {:ok, %{title: String.t(), text: String.t()}} | {:error, term()}
  def from_file(path) when is_binary(path) do
    ext = path |> Path.extname() |> String.downcase()

    cond do
      ext == ".pdf" ->
        pdf_to_text(path)

      ext in [".txt", ".md", ".markdown"] ->
        {:ok, %{title: Path.basename(path), text: File.read!(path)}}

      true ->
        {:error, {:unsupported_file_type, ext}}
    end
  end

  defp html_to_text(url, body) do
    try do
      doc = Floki.parse_document!(body)

      title =
        doc |> Floki.find("title") |> Floki.text() |> clean_line()

      nodes =
        case Floki.find(doc, "article") do
          [] ->
            case Floki.find(doc, "main") do
              [] -> Floki.find(doc, "body")
              main -> main
            end

          article ->
            article
        end

      text =
        nodes
        |> Floki.filter_out(
          "script, style, nav, header, footer, noscript, form, svg, iframe, aside"
        )
        |> Floki.text(sep: "\n")
        |> clean_multiline()

      {:ok, %{title: title, text: text, url: url}}
    rescue
      e -> {:error, Exception.message(e)}
    end
  end

  defp pdf_to_text(path) do
    task = Task.async(fn -> System.cmd("pdftotext", ["-layout", path, "-"]) end)

    case Task.yield(task, 60_000) || Task.shutdown(task, :brutal_kill) do
      {:ok, {out, 0}} -> {:ok, %{title: Path.basename(path), text: out}}
      {:ok, {out, code}} -> {:error, {:pdftotext, code, String.slice(out, 0, 200)}}
      {:exit, reason} -> {:error, {:pdftotext_exit, inspect(reason)}}
      nil -> {:error, :pdftotext_timeout}
    end
  end

  defp clean_line(text) do
    text
    |> to_string()
    |> String.replace(~r/\s+/, " ")
    |> String.trim()
  end

  defp clean_multiline(text) do
    text
    |> to_string()
    |> String.replace("\r", "")
    |> String.split("\n")
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.join("\n")
    |> String.slice(0, @max_chars)
  end
end
