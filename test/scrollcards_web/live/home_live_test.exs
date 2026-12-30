defmodule ScrollcardsWeb.HomeLiveTest do
  use ScrollcardsWeb.ConnCase, async: true

  import Ecto.Query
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

  test "les contenus se chargent par 4 avec un scroll infini", %{conn: conn} do
    user = user()

    {:ok, pastille} =
      Content.create_pastille(user, %{kind: "contenu", status: "prete", name: "Pagination"})

    for i <- 0..9 do
      {:ok, _} =
        Content.create_contenu(pastille, %{title: "Sujet #{i}", body: "texte", position: i})
    end

    conn = login(conn, user)
    {:ok, view, _html} = live(conn, ~p"/")

    view |> element("#pastille-#{pastille.id}") |> render_click()

    assert has_element?(view, "article[id^='contenu-']")
    assert length(content_articles(view)) == 4
    assert render(view) =~ "10 contenu(s)"
    assert has_element?(view, "#contenus-more")

    render_hook(view, "load_more", %{})
    assert length(content_articles(view)) == 8
    assert has_element?(view, "#contenus-more")

    render_hook(view, "load_more", %{})
    assert length(content_articles(view)) == 10
    refute has_element?(view, "#contenus-more")
  end

  test "le menu compte s'ouvre au clic, affiche l'email et change l'avatar", %{conn: conn} do
    user = user()
    conn = login(conn, user)
    {:ok, view, html} = live(conn, ~p"/")

    assert html =~ "user-menu-btn"
    refute has_element?(view, "#user-menu")

    view |> element("#user-menu-btn") |> render_click()
    assert has_element?(view, "#user-menu")
    assert view |> element("#user-menu") |> render() =~ user.email
    assert has_element?(view, "#user-logout")

    src1 = view |> element("#user-menu img") |> render() |> src_from_html()
    view |> element("#user-avatar-random") |> render_click()
    src2 = view |> element("#user-menu img") |> render() |> src_from_html()

    assert src2 != src1
    assert has_element?(view, "#user-menu")
    assert Scrollcards.Accounts.get_user(user.id).avatar_url == src2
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

  test "la pastille sélectionnée est dans l'URL et restaurée au rechargement", %{conn: conn} do
    user = user()

    {:ok, p1} =
      Content.create_pastille(user, %{kind: "contenu", status: "prete", name: "Premiere"})

    {:ok, _} =
      Content.create_contenu(p1, %{title: "Contenu de la premiere", body: "x", position: 0})

    {:ok, p2} =
      Content.create_pastille(user, %{kind: "contenu", status: "prete", name: "Deuxieme"})

    {:ok, _} =
      Content.create_contenu(p2, %{title: "Contenu de la deuxieme", body: "x", position: 0})

    conn = login(conn, user)
    {:ok, view, _html} = live(conn, ~p"/")

    view |> element("#pastille-#{p2.id}") |> render_click()
    assert_patch(view, ~p"/?pastille=#{p2.id}")
    assert render(view) =~ "Contenu de la deuxieme"

    {:ok, reloaded, _html} = live(conn, ~p"/?pastille=#{p2.id}")
    assert render(reloaded) =~ "Contenu de la deuxieme"
    refute render(reloaded) =~ "Contenu de la premiere"

    # Un id inconnu retombe sur la première pastille
    {:ok, fallback, _html} = live(conn, ~p"/?pastille=999999")
    assert render(fallback) =~ "Contenu de la premiere"
  end

  test "le compteur de fiches ouvre la liste des fiches avec suppression", %{conn: conn} do
    user = user()

    {:ok, pastille} =
      Content.create_pastille(user, %{kind: "fiches", status: "prete", name: "Fiches test"})

    {:ok, f1} =
      Content.create_fiche(pastille, %{
        question: "Question un",
        reponse: "Reponse un",
        position: 0
      })

    {:ok, _f2} =
      Content.create_fiche(pastille, %{
        question: "Question deux",
        reponse: "Reponse deux",
        position: 1
      })

    conn = login(conn, user)
    {:ok, view, _html} = live(conn, ~p"/?pastille=#{pastille.id}")

    view |> element("#items-btn") |> render_click()

    assert has_element?(view, "#modal-items")
    assert has_element?(view, "#item-row-fiche-#{f1.id}")
    assert render(view) =~ "Question deux"

    # Les réglages ne listent plus les fiches
    view |> element("#items-x") |> render_click()
    view |> element("#settings-btn") |> render_click()
    refute has_element?(view, "#modal-items")
    view |> element("#settings-x") |> render_click()

    view |> element("#items-btn") |> render_click()
    view |> element("#supprimer-item-fiche-#{f1.id}") |> render_click()

    refute has_element?(view, "#item-row-fiche-#{f1.id}")
    assert render(view) =~ "Question deux"
    assert Content.fiches_count(pastille.id) == 1
  end

  test "le compteur de contenus ouvre la liste des contenus avec suppression", %{conn: conn} do
    user = user()

    {:ok, pastille} =
      Content.create_pastille(user, %{kind: "contenu", status: "prete", name: "Contenus test"})

    {:ok, c1} =
      Content.create_contenu(pastille, %{title: "Titre un", body: "Texte un", position: 0})

    conn = login(conn, user)
    {:ok, view, _html} = live(conn, ~p"/?pastille=#{pastille.id}")

    view |> element("#items-btn") |> render_click()
    assert has_element?(view, "#modal-items")
    assert has_element?(view, "#item-row-contenu-#{c1.id}")
    assert render(view) =~ "Titre un"

    view |> element("#supprimer-item-contenu-#{c1.id}") |> render_click()
    refute has_element?(view, "#item-row-contenu-#{c1.id}")
    assert Content.count_contenus(pastille.id) == 0
  end

  test "chercher sur internet depuis un contenu ajoute un seul contenu dans la même pastille", %{
    conn: conn
  } do
    user = user()

    {:ok, pastille} =
      Content.create_pastille(user, %{kind: "contenu", status: "prete", name: "Source"})

    {:ok, contenu} =
      Content.create_contenu(pastille, %{
        title: "Agents autonomes",
        body: "Corps de l'article",
        position: 0
      })

    conn = login(conn, user)
    {:ok, view, _html} = live(conn, ~p"/?pastille=#{pastille.id}")
    pastilles_before = length(Content.list_pastilles(user.id))

    view |> element("#chercher-internet-#{contenu.id}") |> render_click()
    assert has_element?(view, "#modal-recherche")
    refute has_element?(view, "#recherche-form input[name='recherche[name]']")

    view
    |> form("#recherche-form", recherche: %{prompt: "trouve des exemples"})
    |> render_submit()

    # Pas de nouvelle pastille : le résultat reste dans la pastille courante
    assert length(Content.list_pastilles(user.id)) == pastilles_before

    job =
      Scrollcards.Repo.one!(
        from j in Scrollcards.Content.GenerationJob,
          where: j.pastille_id == ^pastille.id,
          order_by: [desc: j.id],
          limit: 1
      )

    assert job.kind == "contenu"
    assert job.prompt =~ "trouve des exemples"
    assert job.prompt =~ "Agents autonomes"
    assert job.prompt =~ "Corps de l'article"
    assert job.inputs["more"] == true
    assert job.inputs["web"] == true
    assert job.inputs["single"] == true
    assert job.inputs["source_contenu_id"] == contenu.id
    assert job.inputs["search_prompt"] == "trouve des exemples"
  end

  test "reponse de recherche : prête carte complète, contenu comme les autres, provenance", %{
    conn: conn
  } do
    user = user()

    {:ok, pastille} =
      Content.create_pastille(user, %{kind: "contenu", status: "prete", name: "Recherche"})

    {:ok, source} =
      Content.create_contenu(pastille, %{title: "Source titre", body: "Corps source", position: 0})

    {:ok, job} =
      Content.create_generation_job(%{
        user_id: user.id,
        pastille_id: pastille.id,
        kind: "contenu",
        prompt: "x",
        inputs: %{
          "more" => true,
          "web" => true,
          "single" => true,
          "source_contenu_id" => source.id,
          "search_prompt" => "ma recherche"
        }
      })

    conn = login(conn, user)
    {:ok, view, _html} = live(conn, ~p"/?pastille=#{pastille.id}")

    # En attente : bouton désactivé affichant le prompt
    assert has_element?(view, "#reponse-#{source.id}[disabled]")
    assert view |> element("#reponse-#{source.id}") |> render() =~ "ma recherche"

    # Date d'ajout visible sur la carte
    assert has_element?(view, "#contenu-date-#{source.id}")
    assert render(view) =~ "Ajouté le "

    # Le job est fini, le titre est créé mais la carte n'est pas prête : toujours en attente
    {:ok, _job} = Content.update_generation_job(job, %{status: "done"})

    {:ok, cible} =
      Content.create_contenu(pastille, %{
        title: "Recherche associé: Titre reponse",
        body: "",
        status: "en_cours",
        position: 1
      })

    {:ok, _assoc} =
      Content.create_contenu_association(%{
        source_contenu_id: source.id,
        cible_contenu_id: cible.id,
        prompt: "une question longue qui doit etre tronquee dans le bouton"
      })

    {:ok, view2, _html} = live(conn, ~p"/?pastille=#{pastille.id}")
    assert has_element?(view2, "#reponse-#{source.id}[disabled]")

    # Carte complète prête
    {:ok, cible} = Content.update_contenu(cible, %{status: "prete", body: "Reponse body"})

    {:ok, view3, _html} = live(conn, ~p"/?pastille=#{pastille.id}")
    assert has_element?(view3, "#reponse-#{source.id}:not([disabled])")
    assert view3 |> element("#reponse-#{source.id}") |> render() =~ "une question longue"
    assert has_element?(view3, "#provenance-#{cible.id}")
    prov_html = view3 |> element("#provenance-#{cible.id}") |> render()
    assert prov_html =~ "une question longue qui doit etre tronquee"
    assert prov_html =~ ~s(title="une question longue qui doit etre tronquee dans le bouton")

    view3 |> element("#reponse-#{source.id}") |> render_click()
    assert_patch(view3, ~p"/?pastille=#{pastille.id}&contenu=#{cible.id}")
    assert has_element?(view3, "article#contenu-#{cible.id}")
    assert render(view3) =~ "Reponse body"
    refute has_element?(view3, "#modal-contenu-focus")

    # La provenance est à côté de Apprendre ça et ramène au contenu source
    view3 |> element("#provenance-#{cible.id}") |> render_click()
    assert_patch(view3, ~p"/?pastille=#{pastille.id}&contenu=#{source.id}")
    assert has_element?(view3, "article#contenu-#{source.id}")
    assert render(view3) =~ "Corps source"
  end

  test "nouvelle UI PC : sidebar, recherche et carrousel", %{conn: conn} do
    user = user()

    {:ok, p1} =
      Content.create_pastille(user, %{kind: "contenu", status: "prete", name: "Premiere"})

    {:ok, p2} =
      Content.create_pastille(user, %{kind: "contenu", status: "prete", name: "Deuxieme"})

    contenus =
      for i <- 0..2 do
        {:ok, c} =
          Content.create_contenu(p1, %{title: "Titre #{i}", body: "texte #{i}", position: i})

        c
      end

    {:ok, _} = Content.create_contenu(p2, %{title: "Autre titre", body: "autre", position: 0})

    conn = login(conn, user)
    {:ok, view, _html} = live(conn, ~p"/?pastille=#{p1.id}")

    # Mobile par défaut
    refute has_element?(view, "#desktop-topbar")

    render_hook(view, "viewport", %{"desktop" => true})

    assert has_element?(view, "#desktop-topbar")
    refute has_element?(view, "header")
    assert has_element?(view, "#user-menu-btn")
    refute has_element?(view, "#user-menu")
    assert has_element?(view, "#source-search-form")
    assert has_element?(view, "#desktop-items-btn")
    assert has_element?(view, "#desktop-settings-btn")
    assert has_element?(view, "#desktop-delete-btn")
    assert has_element?(view, "#desktop-fullscreen-btn")
    refute has_element?(view, "#desktop-random-avatar-btn")
    refute has_element?(view, "#desktop-download-btn")
    assert length(content_articles(view)) == 3
    assert view |> element("#desktop-topbar > span") |> render() =~ "Premiere"
    refute render(view) =~ "contenu(s)"
    refute has_element?(view, "#card-next")

    view |> element("#user-menu-btn") |> render_click()
    assert has_element?(view, "#user-menu")
    assert view |> element("#user-menu") |> render() =~ user.email
    view |> element("#user-menu-btn") |> render_click()

    # ?contenu=<id> affiche directement ce contenu dans le carrousel
    target = Enum.at(contenus, 2)
    render_patch(view, ~p"/?pastille=#{p1.id}&contenu=#{target.id}")
    assert has_element?(view, "#contenu-#{target.id}")
    assert has_element?(view, "#contenu-focus-#{target.id}[phx-hook='ScrollIntoView']")
    assert render(view) =~ "Titre 2"

    view |> form("#source-search-form", q: "Deux") |> render_change()
    assert has_element?(view, "#pastille-#{p2.id}")
    refute has_element?(view, "#pastille-#{p1.id}")
  end

  test "la bordure des cartes dépend du type de pastille", %{conn: conn} do
    user = user()
    {:ok, cp} = Content.create_pastille(user, %{kind: "contenu", status: "prete", name: "C"})
    {:ok, cc} = Content.create_contenu(cp, %{title: "T", body: "b", position: 0})
    {:ok, fp} = Content.create_pastille(user, %{kind: "flux", status: "prete", name: "F"})
    {:ok, fc} = Content.create_contenu(fp, %{title: "TF", body: "b", position: 0})
    {:ok, qp} = Content.create_pastille(user, %{kind: "fiches", status: "prete", name: "Q"})
    {:ok, _} = Content.create_fiche(qp, %{question: "Q?", reponse: "R", position: 0})
    conn = login(conn, user)

    {:ok, view, _} = live(conn, ~p"/?pastille=#{cp.id}")
    assert view |> element("#contenu-#{cc.id}") |> render() =~ "border-emerald-400/30"

    {:ok, view2, _} = live(conn, ~p"/?pastille=#{fp.id}")
    assert view2 |> element("#contenu-#{fc.id}") |> render() =~ "border-sky-400/30"

    {:ok, view3, _} = live(conn, ~p"/?pastille=#{qp.id}")
    assert view3 |> element("#fiche-zone") |> render() =~ "border-violet-400/30"
  end

  test "sur PC le bouton + n'apparaît que pour ajouter une fiche en mode question", %{conn: conn} do
    user = user()

    {:ok, contenu_p} =
      Content.create_pastille(user, %{kind: "contenu", status: "prete", name: "Contenu"})

    {:ok, fiches_p} =
      Content.create_pastille(user, %{kind: "fiches", status: "prete", name: "Questions"})

    conn = login(conn, user)

    {:ok, view, _html} = live(conn, ~p"/?pastille=#{contenu_p.id}")
    render_hook(view, "viewport", %{"desktop" => true})
    refute has_element?(view, "#desktop-add-btn")
    refute has_element?(view, "#new-fiche-btn")

    view |> element("#pastille-#{fiches_p.id}") |> render_click()
    assert has_element?(view, "#new-fiche-btn")
    refute has_element?(view, "#desktop-add-btn")
    view |> element("#new-fiche-btn") |> render_click()
    assert has_element?(view, "#modal-fiche-manuelle")
  end

  test "le lien saisi à la création d'un contenu est transmis au job", %{conn: conn} do
    user = user()
    conn = login(conn, user)
    {:ok, view, _html} = live(conn, ~p"/")

    view |> element("#plus-btn") |> render_click()
    view |> element("#menu-creer") |> render_click()
    view |> element("#add-link-creer") |> render_click()

    view
    |> form("#creer-form",
      creer: %{name: "Actor", prompt: "explique le modele actor"},
      link: "https://example.com/actor-model"
    )
    |> render_submit()

    job = Scrollcards.Repo.one!(Scrollcards.Content.GenerationJob)
    assert job.inputs["links"] == ["https://example.com/actor-model"]
  end

  defp content_articles(view) do
    Regex.scan(~r/<article[^>]*id="contenu-\d+"/, render(view))
  end

  defp src_from_html(html) do
    case Regex.run(~r/src="([^"]+)"/, html) do
      [_, src] -> src
      _ -> nil
    end
  end
end
