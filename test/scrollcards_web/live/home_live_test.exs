defmodule ScrollcardsWeb.HomeLiveTest do
  use ScrollcardsWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias Scrollcards.{Accounts, Content}

  defp user do
    {:ok, user} =
      Accounts.create_user(%{
        email: "home#{System.unique_integer([:positive])}@x.dev",
        password: "secret123"
      })

    user
  end

  defp login(conn, user) do
    post(conn, ~p"/login", session: %{"email" => user.email, "password" => "secret123"})
  end

  test "les réglages d'une pastille non-flux permettent de régénérer l'avatar", %{conn: conn} do
    user = user()

    {:ok, pastille} =
      Content.create_pastille(user, %{kind: "fiches", status: "prete", name: "Avatar test"})

    conn = login(conn, user)
    {:ok, view, _html} = live(conn, ~p"/")

    view |> element("#pastille-#{pastille.id}") |> render_click()
    view |> element("#settings-btn") |> render_click()

    assert has_element?(view, "#random-avatar")
    assert has_element?(view, "#modal-settings img[src^='data:image/svg+xml']")

    src1 = view |> element("#modal-settings img") |> render() |> src_from_html()
    view |> element("#random-avatar") |> render_click()
    src2 = view |> element("#modal-settings img") |> render() |> src_from_html()

    assert src1 != src2
  end

  test "les réglages d'une pastille flux n'affichent pas le choix d'avatar", %{conn: conn} do
    user = user()

    {:ok, pastille} =
      Content.create_pastille(user, %{
        kind: "flux",
        status: "prete",
        name: "Flux test",
        url: "https://example.com/rss"
      })

    conn = login(conn, user)
    {:ok, view, _html} = live(conn, ~p"/")

    view |> element("#pastille-#{pastille.id}") |> render_click()
    view |> element("#settings-btn") |> render_click()

    refute has_element?(view, "#random-avatar")
  end

  defp src_from_html(html) do
    case Regex.run(~r/src="([^"]+)"/, html) do
      [_, src] -> src
      _ -> nil
    end
  end
end
