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
      [
        node |> SweetXml.xpath(~x"link[@rel='alternate']/@href"s),
        node |> SweetXml.xpath(~x"link[@href][1]/@href"s),
        node |> SweetXml.xpath(~x"link/text()"s)
      ]
      |> Enum.map(fn v -> to_string(v) |> String.trim() end)
      |> Enum.find("", &(&1 != ""))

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

    image_url = extract_image(node, link)

    %{
      title: title,
      body: body,
      link: link,
      published_at: parse_date(pub),
      image_url: image_url
    }
  end

  # Miniature : balises média du flux d'abord, sinon première <img> du HTML, sinon
  # miniature YouTube déduite de la vidéo (les flux YouTube n'exposent pas l'image
  # dans un champ standard).
  defp extract_image(node, link) do
    from_media =
      [
        ~x"*[name()='media:thumbnail']/@url"s,
        ~x"*[name()='media:group']/*[name()='media:thumbnail']/@url"s,
        ~x"*[name()='media:content'][@medium='image']/@url"s,
        ~x"*[name()='media:content'][starts-with(@type, 'image')]/@url"s,
        ~x"*[name()='itunes:image']/@href"s,
        ~x"enclosure[starts-with(@type, 'image')]/@url"s,
        ~x"*[name()='link'][@rel='enclosure'][starts-with(@type, 'image')]/@href"s
      ]
      |> Enum.map(fn path -> node |> SweetXml.xpath(path) |> clean() || "" end)
      |> Enum.find("", &(&1 != ""))

    from_media =
      if from_media == "" do
        html =
          [~x"description/text()"s, ~x"*[name()='content:encoded']/text()"s]
          |> Enum.map(fn path -> node |> SweetXml.xpath(path) |> to_string() end)
          |> Enum.find("", &(&1 != ""))

        case Regex.run(~r/<img[^>]+src=["']([^"']+)["']/i, html) do
          [_, src] -> src
          _ -> ""
        end
      else
        from_media
      end

    url =
      cond do
        from_media != "" -> from_media
        true -> youtube_thumbnail(link)
      end

    normalize_image_url(url)
  end

  defp youtube_thumbnail(nil), do: nil

  defp youtube_thumbnail(link) do
    cond do
      m =
          Regex.run(
            ~r/(?:youtube\.com\/watch\?(?:.*&)?v=|youtu\.be\/|youtube\.com\/shorts\/|youtube\.com\/embed\/)([\w-]{11})/,
            link
          ) ->
        id = Enum.at(m, 1)

        # Shorts : `oar2` = image verticale d'origine ; sinon `hqdefault` (4:3,
        # recadrée proprement en 16:9 par object-cover).
        suffix = if String.contains?(link, "/shorts/"), do: "oar2", else: "hqdefault"
        "https://i.ytimg.com/vi/#{id}/#{suffix}.jpg"

      true ->
        nil
    end
  end

  defp normalize_image_url(nil), do: nil
  defp normalize_image_url(""), do: nil

  defp normalize_image_url("//" <> rest), do: "https://" <> rest

  defp normalize_image_url(url) do
    if String.starts_with?(url, ["http://", "https://"]), do: url, else: nil
  end

  defp parse_date(""), do: nil

  # ISO 8601 (Atom) ou RFC 822/1123 (RSS : "Wed, 23 Dec 2026 17:14:40 GMT").
  defp parse_date(str) do
    case DateTime.from_iso8601(str) do
      {:ok, dt, _} ->
        dt

      _ ->
        case safe_httpd_date(str) do
          {:ok, {{y, m, d}, {hh, mm, ss}}} ->
            {:ok, dt} = DateTime.new(Date.new!(y, m, d), Time.new!(hh, mm, ss))
            dt

          _ ->
            nil
        end
    end
  end

  defp safe_httpd_date(str) do
    {:ok, :httpd_util.convert_request_date(String.to_charlist(str))}
  rescue
    _ -> :error
  catch
    _, _ -> :error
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
