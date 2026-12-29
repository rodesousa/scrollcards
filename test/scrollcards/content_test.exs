defmodule Scrollcards.ContentTest do
  use Scrollcards.DataCase, async: true

  alias Scrollcards.{Accounts, Content}

  defp user do
    {:ok, user} =
      Accounts.create_user(%{
        email: "test#{System.unique_integer([:positive])}@x.dev",
        password: "secret123"
      })

    user
  end

  test "une demande « créer un contenu » crée une pastille avec ses contenus" do
    user = user()

    {:ok, pastille} =
      Content.create_pastille(user, %{kind: "contenu", status: "prete", name: "One Piece"})

    {:ok, _} = Content.create_contenu(pastille, %{title: "Sujet 1", body: "texte", position: 0})
    {:ok, _} = Content.create_contenu(pastille, %{title: "Sujet 2", body: "texte", position: 1})

    assert [%{title: "Sujet 1"}, %{title: "Sujet 2"}] = Content.list_contenus(pastille.id)
    assert [%{name: "One Piece"}] = Content.list_pastilles(user.id)
  end

  test "une pastille non-flux reçoit un avatar identicon à la création, pas une pastille flux" do
    user = user()

    {:ok, fiches} =
      Content.create_pastille(user, %{kind: "fiches", status: "en_cours", name: "Avec avatar"})

    assert String.starts_with?(fiches.avatar_url, "data:image/svg+xml;base64,")

    {:ok, flux} = Content.create_pastille(user, %{kind: "flux", status: "en_cours", name: "Flux"})
    assert flux.avatar_url == nil
  end

  test "une fiche est due tout de suite, puis FSRS fixe la prochaine échéance" do
    user = user()

    {:ok, pastille} =
      Content.create_pastille(user, %{kind: "fiches", status: "prete", name: "Fiches"})

    {:ok, fiche} = Content.create_fiche(pastille, %{question: "Q ?", reponse: "R."})

    assert Content.due_count(pastille.id) == 1
    assert [%{id: id}] = Content.due_fiches(pastille.id)
    assert id == fiche.id

    {:ok, state} = Content.rate_fiche(fiche, :good)
    assert state.reps == 1
    assert DateTime.compare(state.due_at, DateTime.utc_now()) == :gt
    assert Content.due_count(pastille.id) == 0
  end

  test "une fiche de plan n'est due qu'une fois la réponse prête" do
    user = user()

    {:ok, pastille} =
      Content.create_pastille(user, %{kind: "fiches", status: "prete", name: "Plan"})

    {:ok, fiche} =
      Content.create_fiche_plan(pastille, %{question: "Q ?", reponse: "", status: "en_cours"})

    assert Content.due_count(pastille.id) == 0

    {:ok, _} = Content.update_fiche(fiche, %{reponse: "R.", status: "prete"})
    {:ok, _} = Content.ensure_fiche_state(fiche)
    assert Content.due_count(pastille.id) == 1
  end

  test "les pastilles sont rangées par position et n'appartiennent qu'à leur user" do
    user = user()
    {:ok, a} = Content.create_pastille(user, %{kind: "flux", status: "prete", name: "A"})
    {:ok, b} = Content.create_pastille(user, %{kind: "contenu", status: "prete", name: "B"})

    assert Enum.map(Content.list_pastilles(user.id), & &1.id) == [a.id, b.id]

    other = user()
    assert_raise Ecto.NoResultsError, fn -> Content.get_pastille!(other.id, a.id) end
  end
end
