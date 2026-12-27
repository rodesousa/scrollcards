defmodule Scrollcards.Flux do
  @moduledoc "Récupération et parsing d'un flux RSS/Atom (Req + SweetXml)."

  import SweetXml, except: [parse: 1]

  @spec fetch(String.t()) :: {:ok, %{title: String.t(), items: [map()]}} | {:error, term()}
  def fetch(url) when is_binary(url) do
    case Req.get(url, decode_body: false, retry: false, receive_timeout: 15_000) do
      {:ok, %Req.Response{status: 200, body: body}} ->
        parse(body)

      {:ok, %Req.Response{status: status}} ->
        {:error, {:http_status, status}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  def parse(body) when is_binary(body) do
    try do
      doc = SweetXml.parse(body)

      title =
        doc
        |> SweetXml.xpath(~x"//channel/title/text() | //feed/title/text()"s)
        |> clean()

      items =
        doc
        |> SweetXml.xpath(~x"//item | //entry"l)
        |> Enum.map(&parse_item/1)
        |> Enum.reject(&(is_nil(&1.title) and is_nil(&1.body)))

      {:ok, %{title: title, items: items}}
    rescue
      e -> {:error, Exception.message(e)}
    end
  end

  defp parse_item(node) do
    title = node |> SweetXml.xpath(~x"title/text()"s) |> clean()

    link =
      case node |> SweetXml.xpath(~x"link/text()"s) do
        "" -> node |> SweetXml.xpath(~x"link/@href"s)
        value -> value
      end

    body =
      [
        ~x"description/text()"s,
        ~x"summary/text()"s,
        ~x"*[name()='content:encoded']/text()"s
      ]
      |> Enum.map(fn path -> node |> SweetXml.xpath(path) |> clean() end)
      |> Enum.find("", &(&1 != ""))

    pub =
      node |> SweetXml.xpath(~x"pubDate/text() | published/text() | updated/text()"s) |> clean()

    %{title: title, body: body, link: link, published_at: parse_date(pub)}
  end

  defp parse_date(""), do: nil

  defp parse_date(str) do
    case DateTime.from_iso8601(str) do
      {:ok, dt, _} -> dt
      _ -> nil
    end
  end

  # Retire les balises HTML et normalise les espaces.
  defp clean(nil), do: nil

  defp clean(text) do
    text
    |> to_string()
    |> String.replace(~r/<[^>]+>/, " ")
    |> String.replace(~r/\s+/, " ")
    |> String.trim()
  end
end
