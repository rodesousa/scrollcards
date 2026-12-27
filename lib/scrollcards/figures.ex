defmodule Scrollcards.Figures do
  @moduledoc "Stockage des figures SVG d'une fiche (nettoyage + media content-addressed)."

  alias Scrollcards.{Content, SvgSanitize}

  @doc "Stocke le SVG nettoyé et l'attache à la fiche (side « figure »)."
  def store_svg(fiche, svg, origin) when is_binary(svg) do
    with {:ok, clean} <- SvgSanitize.sanitize(svg),
         {:ok, media} <-
           Content.store_media(%{content: clean, mime: "image/svg+xml", origin: origin}) do
      Content.attach_fiche_media(fiche, media, "figure")
    end
  end

  def store_svg(_fiche, _svg, _origin), do: :skip

  @doc "Stocke le SVG nettoyé et l'attache à un contenu (contenus.figure_media_id)."
  def store_contenu_svg(contenu, svg, origin) when is_binary(svg) do
    with {:ok, clean} <- SvgSanitize.sanitize(svg),
         {:ok, media} <-
           Content.store_media(%{content: clean, mime: "image/svg+xml", origin: origin}) do
      Content.update_contenu(contenu, %{figure_media_id: media.id})
    end
  end

  def store_contenu_svg(_contenu, _svg, _origin), do: :skip
end
