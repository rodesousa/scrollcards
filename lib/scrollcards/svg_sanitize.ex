defmodule Scrollcards.SvgSanitize do
  @moduledoc """
  Nettoyage minimal d'un SVG généré par le LLM avant stockage : pas de script,
  pas de foreignObject, pas de gestionnaires d'événements, pas de liens externes.
  Renvoie {:ok, svg} ou {:error, reason}.
  """

  @max_bytes 60_000

  def sanitize(svg) when is_binary(svg) do
    svg = String.trim(svg)

    cond do
      byte_size(svg) > @max_bytes ->
        {:error, :too_big}

      not String.contains?(svg, "<svg") or not String.contains?(svg, "</svg>") ->
        {:error, :not_svg}

      true ->
        cleaned =
          svg
          |> strip_block("script")
          |> strip_block("foreignObject")
          |> strip_block("iframe")
          |> String.replace(~r/\son[a-z]+\s*=\s*"[^"]*"/i, "")
          |> String.replace(~r/\son[a-z]+\s*=\s*'[^']*'/i, "")
          |> String.replace(~r/javascript:/i, "")
          |> String.replace(~r/(href|xlink:href)\s*=\s*"(?!#)[^"]*"/i, "")

        {:ok, cleaned}
    end
  end

  def sanitize(_), do: {:error, :not_binary}

  defp strip_block(svg, tag) do
    Regex.replace(~r/<#{tag}\b[^>]*>.*?<\/#{tag}\s*>/is, svg, "")
  end
end
