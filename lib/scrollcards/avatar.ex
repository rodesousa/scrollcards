defmodule Scrollcards.Avatar do
  @moduledoc """
  Avatars « identicon » façon GitHub : un motif symétrique 5×5 sur une grille,
  avec une couleur dérivée de la graine. Généré en SVG et stocké en data URI
  dans `pastilles.avatar_url` (aucun fichier ni service externe).
  """

  @doc "Nouvel identicon aléatoire (data URI SVG)."
  @spec random() :: String.t()
  def random do
    identicon(Base.encode16(:crypto.strong_rand_bytes(8)))
  end

  @doc "Identicon déterministe pour une graine donnée (data URI SVG)."
  @spec identicon(String.t()) :: String.t()
  def identicon(seed) when is_binary(seed) do
    hash = :crypto.hash(:sha256, seed)
    <<h1, h2, rest::binary>> = hash

    hue = rem(h1 * 256 + h2, 360)
    color = "hsl(#{hue}, 68%, 62%)"
    background = "hsl(#{hue}, 32%, 16%)"

    # 15 bits utiles : colonnes 0..2 × lignes 0..4, les colonnes 3 et 4
    # reprennent le miroir de 1 et 0.
    bits =
      for i <- 0..14 do
        byte = :binary.at(rest, rem(i, byte_size(rest)))
        Bitwise.band(Bitwise.bsr(byte, rem(i, 8)), 1) == 1
      end

    bits = if Enum.any?(bits), do: bits, else: List.replace_at(bits, 7, true)

    rects =
      for row <- 0..4,
          col <- 0..2,
          Enum.at(bits, row * 3 + col),
          mirror <- Enum.uniq([col, 4 - col]) do
        x = 10 + mirror * 16.4
        y = 10 + row * 16.4

        ~s(<rect x="#{Float.round(x, 1)}" y="#{Float.round(y, 1)}" width="14.4" height="14.4" rx="2.4"/>)
      end

    svg =
      ~s(<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">) <>
        ~s(<rect width="100" height="100" fill="#{background}"/>) <>
        ~s(<g fill="#{color}">#{Enum.join(rects)}</g></svg>)

    "data:image/svg+xml;base64," <> Base.encode64(svg)
  end
end
