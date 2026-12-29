defmodule Scrollcards.Flux do
  @moduledoc "Récupération et parsing d'un flux RSS/Atom (Req + SweetXml)."

  import SweetXml, except: [parse: 1]

  @spec fetch(String.t()) :: {:ok, %{title: String.t(), items: [map()]}} | {:error, term()}
  def fetch(url) when is_binary(url) do
    url = Regex.replace(~r{([^:])//+}, url, "\\1/")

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

      {:ok, %{title: title, items: items, image: parse_feed_image(doc)}}
    rescue
      e -> {:error, Exception.message(e)}
    end
  end

  # Avatar du flux : image/logo portés par le flux lui-même (RSS <image>,
  # Atom <icon>/<logo>, itunes:image), sinon l'icône du site.
  defp parse_feed_image(doc) do
    [
      ~x"//channel/image/url/text()"s,
      ~x"//feed/icon/text()"s,
      ~x"//feed/logo/text()"s,
      ~x"//channel/*[name()='itunes:image']/@href"s,
      ~x"//feed/*[name()='itunes:image']/@href"s
    ]
    |> Enum.map(fn path -> doc |> SweetXml.xpath(path) |> clean() end)
    |> Enum.find(nil, &(&1 != nil and &1 != ""))
    |> normalize_image_url()
  rescue
    _ -> nil
  end

  @doc """
  Avatar d'une chaîne YouTube à partir de l'URL de son flux Atom
  (`…?channel_id=UC…`) : l'image n'est pas dans le flux, on la lit dans la
  meta og:image de la page de la chaîne.
  """
  def youtube_channel_avatar(url) when is_binary(url) do
    case Regex.run(~r/channel_id=([\w-]+)/, url) do
      [_, channel_id] ->
        page_url = "https://www.youtube.com/channel/#{channel_id}"

        case Req.get(page_url, decode_body: false, retry: false, receive_timeout: 15_000) do
          {:ok, %Req.Response{status: 200, body: body}} ->
            case Regex.run(~r/<meta property="og:image" content="([^"]+)"/, body) do
              [_, image] -> normalize_avatar(image)
              _ -> nil
            end

          _ ->
            nil
        end

      _ ->
        nil
    end
  end

  def youtube_channel_avatar(_), do: nil

  @doc "Icône du site hébergeant le flux (apple-touch-icon / favicon du site, sinon favicon Google)."
  def favicon(url) when is_binary(url) do
    case URI.parse(url) do
      %URI{scheme: scheme, host: host} when is_binary(host) and host != "" ->
        base = "#{scheme || "https"}://#{host}"
        site_icon(base) || "https://www.google.com/s2/favicons?domain=#{host}&sz=128"

      _ ->
        nil
    end
  end

  def favicon(_), do: nil

  # Cherche dans le <head> de la page d'accueil la meilleure icône déclarée
  # (apple-touch-icon en priorité, puis SVG, puis le plus grand sizes=).
  defp site_icon(base) do
    case Req.get(base, decode_body: false, retry: false, receive_timeout: 8_000) do
      {:ok, %Req.Response{status: 200, body: body}} ->
        tags =
          Regex.scan(~r/<link\b[^>]*>/i, body)
          |> Enum.map(fn [tag] ->
            rel = (attr(tag, "rel") || "") |> String.downcase()
            href = attr(tag, "href")

            size =
              case Regex.run(~r/sizes=["'](\d+)x\d+["']/i, tag) do
                [_, n] -> String.to_integer(n)
                _ -> 0
              end

            {rel, href, size}
          end)
          |> Enum.filter(fn {rel, href, _} ->
            is_binary(href) and href != "" and String.contains?(rel, "icon")
          end)

        case tags do
          [] ->
            nil

          _ ->
            {_rel, href, _size} =
              Enum.max_by(tags, fn {rel, href, size} ->
                kind =
                  cond do
                    String.contains?(rel, "apple-touch-icon") -> 2
                    String.ends_with?(String.downcase(href), ".svg") -> 1
                    true -> 0
                  end

                {kind, size}
              end)

            try do
              base
              |> Kernel.<>("/")
              |> URI.merge(href)
              |> to_string()
              |> normalize_image_url()
            rescue
              _ -> nil
            end
        end

      _ ->
        nil
    end
  end

  defp attr(tag, name) do
    case Regex.run(~r/\b#{name}\s*=\s*["']([^"']*)["']/i, tag) do
      [_, value] -> value
      _ -> nil
    end
  end

  defp normalize_avatar(url) when is_binary(url) do
    url = normalize_image_url(url)
    if url, do: Regex.replace(~r/=s\d+/, url, "=s176"), else: nil
  end

  defp normalize_avatar(_), do: nil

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
