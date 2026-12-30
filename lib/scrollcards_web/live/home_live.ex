defmodule ScrollcardsWeb.HomeLive do
  use ScrollcardsWeb, :live_view

  alias Scrollcards.{Content, GenerationQueue}
  alias Scrollcards.Workers

  @input_class "w-full rounded-xl border border-white/10 bg-white/[0.04] px-3 py-2.5 text-sm text-zinc-100 placeholder:text-zinc-600 focus:border-emerald-400/50 focus:outline-none"
  @file_class "w-full text-xs text-zinc-400 file:mr-3 file:rounded-lg file:border-0 file:bg-white/10 file:px-3 file:py-1.5 file:text-xs file:text-zinc-200"
  @contenus_page_size 4

  @impl true
  def mount(_params, _session, socket) do
    user = socket.assigns.current_user

    if connected?(socket) do
      Phoenix.PubSub.subscribe(Scrollcards.PubSub, "user:#{user.id}")
    end

    socket =
      socket
      |> allow_upload(:files,
        accept: ~w(.pdf .txt .md .docx),
        max_entries: 1,
        max_file_size: 20_000_000
      )
      |> assign(:user_menu_open, false)
      |> assign(:menu_open, false)
      |> assign(:modal, nil)
      |> assign(:cible, nil)
      |> assign(:revealed, false)
      |> assign(:contenus_limit, @contenus_page_size)
      |> assign(:contenus_total, 0)
      |> assign(:fiche, nil)
      |> assign(:due_count, 0)
      |> assign(:pending_count, 0)
      |> assign(:total_fiches, 0)
      |> assign(:items_list, nil)
      |> assign(:focus_contenu, nil)
      |> assign(:search_states, %{})
      |> assign(:provenances, %{})
      |> assign(:desktop, false)
      |> assign(:card_index, 0)
      |> assign(:source_query, "")
      |> assign(:settings, nil)
      |> assign(:form_more, more_form())
      |> assign(:more_has_docs, false)
      |> assign(:show_contenu_figure, nil)
      |> assign(:contenu_tabs, %{})
      |> assign(:contenu_fig_pending, MapSet.new())
      |> assign(:contenu_playing, MapSet.new())
      |> assign(:selected, nil)
      |> assign(:contenus, [])
      |> assign(:pastilles, [])
      |> assign(:matiere_creer, nil)
      |> assign(:matiere_apprendre, nil)
      |> assign(:input_class, @input_class)
      |> assign(:file_class, @file_class)
      |> assign_forms()
      |> load_pastilles()

    {:ok, socket}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    socket = load_pastilles(socket)
    requested = parse_id(params["pastille"])
    current = selected_id(socket.assigns.selected)

    socket =
      cond do
        requested != nil and requested != current and
            Enum.any?(socket.assigns.pastilles, &(&1.id == requested)) ->
          select_pastille(socket, requested)

        socket.assigns.selected == nil ->
          case socket.assigns.pastilles do
            [p | _] -> select_pastille(socket, p.id)
            [] -> socket
          end

        true ->
          socket
      end

    {:noreply, assign_focus_contenu(socket, params["contenu"])}
  end

  ## Events

  @impl true
  def handle_event("menu", _params, socket) do
    {:noreply, assign(socket, :menu_open, not socket.assigns.menu_open)}
  end

  def handle_event("open_modal", %{"kind" => kind}, socket)
      when kind in ~w(creer apprendre flux) do
    {:noreply,
     socket
     |> assign(:modal, String.to_existing_atom(kind))
     |> assign(:menu_open, false)
     |> assign_forms()}
  end

  def handle_event("close_modal", _params, socket) do
    {:noreply, assign(socket, modal: nil, cible: nil)}
  end

  def handle_event("select", %{"id" => id}, socket) do
    {:noreply, push_patch(socket, to: ~p"/?pastille=#{parse_id(id)}")}
  end

  def handle_event("viewport", %{"desktop" => desktop}, socket) when is_boolean(desktop) do
    if desktop == socket.assigns.desktop do
      {:noreply, socket}
    else
      {:noreply, socket |> assign(:desktop, desktop) |> load_selected()}
    end
  end

  def handle_event("search_sources", %{"q" => query}, socket) do
    {:noreply, assign(socket, :source_query, to_string(query))}
  end

  def handle_event("card_prev", _params, socket) do
    {:noreply, assign(socket, :card_index, max(socket.assigns.card_index - 1, 0))}
  end

  def handle_event("card_next", _params, socket) do
    max_index = max(socket.assigns.contenus_total - 1, 0)
    {:noreply, assign(socket, :card_index, min(socket.assigns.card_index + 1, max_index))}
  end

  def handle_event("open_contenu", %{"id" => id}, socket) do
    case socket.assigns.selected do
      %Content.Pastille{id: pastille_id} ->
        contenu_id = parse_id(id)

        if contenu_id do
          {:noreply, push_patch(socket, to: ~p"/?pastille=#{pastille_id}&contenu=#{contenu_id}")}
        else
          {:noreply, socket}
        end

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("close_contenu_focus", _params, socket) do
    case socket.assigns.selected do
      %Content.Pastille{id: pastille_id} ->
        {:noreply, push_patch(socket, to: ~p"/?pastille=#{pastille_id}")}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("validate", _params, socket) do
    {:noreply, socket}
  end

  def handle_event("add_link", %{"kind" => kind}, socket) when kind in ~w(creer apprendre) do
    key = matiere_key(kind)

    if socket.assigns[key] == nil and socket.assigns.uploads.files.entries == [] do
      {:noreply, assign(socket, key, :link)}
    else
      {:noreply, socket}
    end
  end

  def handle_event("remove_link", %{"kind" => kind}, socket) when kind in ~w(creer apprendre) do
    {:noreply, assign(socket, matiere_key(kind), nil)}
  end

  def handle_event("cancel_upload", %{"ref" => ref}, socket) do
    {:noreply, cancel_upload(socket, :files, ref)}
  end

  def handle_event("load_more", _params, socket) do
    new_limit =
      min(socket.assigns.contenus_limit + @contenus_page_size, socket.assigns.contenus_total)

    socket =
      case socket.assigns.selected do
        %Content.Pastille{id: id, kind: kind} when kind != "fiches" ->
          socket
          |> assign(:contenus_limit, new_limit)
          |> assign(:contenus, Content.list_contenus(id, limit: new_limit, offset: 0))

        _ ->
          socket
      end

    {:reply, %{loaded: socket.assigns.contenus_limit, total: socket.assigns.contenus_total},
     socket}
  end

  def handle_event("need", %{"kind" => kind, "id" => id}, socket) do
    with %Content.Pastille{} = pastille <- socket.assigns.selected do
      GenerationQueue.request_body(pastille, kind, String.to_integer(to_string(id)))
    end

    {:noreply, socket}
  end

  def handle_event("leave", %{"kind" => kind, "id" => id}, socket) do
    with %Content.Pastille{} = pastille <- socket.assigns.selected do
      GenerationQueue.cancel_body(pastille, kind, String.to_integer(to_string(id)))
    end

    {:noreply, socket}
  end

  def handle_event("open_delete", _params, socket) do
    case socket.assigns.selected do
      %Content.Pastille{} -> {:noreply, assign(socket, modal: :supprimer)}
      _ -> {:noreply, socket}
    end
  end

  def handle_event("confirm_delete", _params, socket) do
    with %Content.Pastille{} = pastille <- socket.assigns.selected do
      {:ok, _} = Content.archive_pastille(pastille)
    end

    socket =
      socket
      |> assign(:modal, nil)
      |> assign(:selected, nil)
      |> load_pastilles()

    case socket.assigns.pastilles do
      [p | _] -> {:noreply, push_patch(socket, to: ~p"/?pastille=#{p.id}")}
      [] -> {:noreply, push_patch(socket, to: ~p"/")}
    end
  end

  def handle_event("open_items", _params, socket) do
    case socket.assigns.selected do
      %Content.Pastille{} = pastille ->
        {:noreply, assign(socket, modal: :items, items_list: build_items(pastille))}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("open_settings", _params, socket) do
    case socket.assigns.selected do
      %Content.Pastille{} = pastille ->
        {:noreply, assign(socket, modal: :settings, settings: build_settings(pastille))}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("random_avatar", _params, socket) do
    with %Content.Pastille{} = pastille <- socket.assigns.selected,
         {:ok, updated} <-
           Content.update_pastille(pastille, %{avatar_url: Scrollcards.Avatar.random()}) do
      {:noreply,
       socket
       |> assign(:selected, updated)
       |> assign(:settings, build_settings(updated))
       |> load_pastilles()}
    else
      _ -> {:noreply, socket}
    end
  end

  def handle_event("toggle_user_menu", _params, socket) do
    {:noreply, update(socket, :user_menu_open, &(!&1))}
  end

  def handle_event("close_user_menu", _params, socket) do
    {:noreply, assign(socket, :user_menu_open, false)}
  end

  def handle_event("random_user_avatar", _params, socket) do
    case Scrollcards.Accounts.update_user_avatar(
           socket.assigns.current_user,
           Scrollcards.Avatar.random()
         ) do
      {:ok, user} -> {:noreply, assign(socket, :current_user, user)}
      {:error, _} -> {:noreply, socket}
    end
  end

  def handle_event("open_more", _params, socket) do
    has_docs = pastille_has_documents?(socket.assigns.selected)

    {:noreply,
     socket
     |> assign(:modal, :more)
     |> assign(:more_has_docs, has_docs)
     |> assign(:form_more, more_form(has_docs))}
  end

  def handle_event("play_youtube", %{"id" => id}, socket) do
    id = String.to_integer(to_string(id))
    {:noreply, assign(socket, :contenu_playing, MapSet.put(socket.assigns.contenu_playing, id))}
  end

  def handle_event("contenu_tab", %{"id" => id, "tab" => tab}, socket)
      when tab in ~w(texte dessin) do
    id = String.to_integer(to_string(id))
    {:noreply, assign(socket, :contenu_tabs, Map.put(socket.assigns.contenu_tabs, id, tab))}
  end

  def handle_event("generate_contenu_figure", %{"id" => id}, socket) do
    id = String.to_integer(to_string(id))

    %{"kind" => "contenu", "id" => id}
    |> Scrollcards.Workers.Figure.new()
    |> Oban.insert()

    {:noreply,
     socket
     |> assign(:contenu_tabs, Map.put(socket.assigns.contenu_tabs, id, "dessin"))
     |> assign(:contenu_fig_pending, MapSet.put(socket.assigns.contenu_fig_pending, id))}
  end

  def handle_event("submit_more", %{"more" => params}, socket) do
    with %Content.Pastille{} = pastille <- socket.assigns.selected do
      kind = if pastille.kind == "contenu", do: "contenu", else: "fiches"

      {:ok, _job} =
        Content.create_generation_job(%{
          user_id: socket.assigns.current_user.id,
          pastille_id: pastille.id,
          kind: kind,
          prompt: params["prompt"],
          inputs: %{"more" => true, "web" => params["web"] == "true"}
        })
        |> tap(fn {:ok, job} ->
          GenerationQueue.enqueue_plan(job.id, socket.assigns.current_user.id)
        end)
    end

    {:noreply, socket |> assign(:modal, nil) |> load_selected()}
  end

  def handle_event("delete_item", %{"kind" => kind, "id" => id}, socket) do
    id = String.to_integer(to_string(id))

    with %Content.Pastille{} = pastille <- socket.assigns.selected do
      case kind do
        "fiche" -> Content.delete_fiche(Content.get_fiche_by_pastille!(pastille.id, id))
        "contenu" -> Content.delete_contenu(Content.get_contenu!(pastille.id, id))
        _ -> :ok
      end
    end

    socket = load_selected(socket)

    socket =
      case socket.assigns.modal do
        :settings ->
          assign(socket, :settings, build_settings(socket.assigns.selected))

        :items ->
          case socket.assigns.selected do
            %Content.Pastille{} = pastille ->
              assign(socket, :items_list, build_items(pastille))

            _ ->
              socket
          end

        _ ->
          socket
      end

    {:noreply, socket}
  end

  def handle_event("flux_mode", %{"mode" => mode}, socket) when mode in ~w(youtube autre) do
    {:noreply, assign(socket, :flux_mode, mode)}
  end

  def handle_event("submit_flux", %{"flux" => params}, socket) do
    user = socket.assigns.current_user
    mode = params["mode"] || socket.assigns.flux_mode

    url =
      case mode do
        "youtube" -> youtube_feed_url(params["youtube_id"])
        _ -> params["url"] |> to_string() |> String.trim()
      end

    if is_nil(url) or not String.starts_with?(url, ["http://", "https://"]) do
      message =
        if mode == "youtube",
          do: "ID de chaîne YouTube manquant ou invalide.",
          else: "URL de flux invalide."

      {:noreply, put_flash(socket, :error, message)}
    else
      case Content.create_pastille(user, %{
             kind: "flux",
             status: "en_cours",
             name: "Flux en cours…",
             url: url
           }) do
        {:ok, pastille} ->
          %{pastille_id: pastille.id} |> Workers.FetchFlux.new() |> Oban.insert()

          {:noreply,
           socket
           |> assign(modal: nil, menu_open: false)
           |> load_pastilles()
           |> push_patch(to: ~p"/?pastille=#{pastille.id}")}

        {:error, _changeset} ->
          {:noreply, put_flash(socket, :error, "URL de flux invalide.")}
      end
    end
  end

  def handle_event("submit_creer", %{"creer" => params} = payload, socket) do
    user = socket.assigns.current_user
    files = store_files(socket)
    # L'input lien est rendu hors du sous-formulaire `creer[...]` : il arrive
    # donc à la racine du payload, pas dans `params`.
    links = links_from(Map.put(params, "link", payload["link"]), files)

    attrs = %{kind: "contenu", status: "en_cours", name: String.trim(params["name"])}

    case Content.create_pastille(user, attrs) do
      {:ok, pastille} ->
        {:ok, _job} =
          Content.create_generation_job(%{
            user_id: user.id,
            pastille_id: pastille.id,
            kind: "contenu",
            prompt: params["prompt"],
            inputs: %{"links" => links, "files" => files}
          })
          |> tap(fn {:ok, job} -> GenerationQueue.enqueue_plan(job.id, user.id) end)

        {:noreply,
         socket
         |> assign(modal: nil, matiere_creer: nil)
         |> load_pastilles()
         |> push_patch(to: ~p"/?pastille=#{pastille.id}")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Nom obligatoire.")}
    end
  end

  def handle_event("submit_apprendre", %{"apprendre" => params} = payload, socket) do
    user = socket.assigns.current_user
    files = store_files(socket)
    links = links_from(Map.put(params, "link", payload["link"]), files)

    attrs = %{kind: "fiches", status: "en_cours", name: String.trim(params["name"])}

    case Content.create_pastille(user, attrs) do
      {:ok, pastille} ->
        {:ok, _job} =
          Content.create_generation_job(%{
            user_id: user.id,
            pastille_id: pastille.id,
            kind: "fiches",
            prompt: params["prompt"],
            inputs: %{"links" => links, "files" => files}
          })
          |> tap(fn {:ok, job} -> GenerationQueue.enqueue_plan(job.id, user.id) end)

        {:noreply,
         socket
         |> assign(modal: nil, matiere_apprendre: nil)
         |> load_pastilles()
         |> push_patch(to: ~p"/?pastille=#{pastille.id}")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Nom obligatoire.")}
    end
  end

  def handle_event("apprendre_ca", %{"id" => id}, socket) do
    contenu = Content.get_contenu!(socket.assigns.selected.id, String.to_integer(id))

    {:noreply,
     socket
     |> assign(:modal, :ca)
     |> assign(:cible, contenu)
     |> assign_forms()}
  end

  def handle_event("chercher_internet", %{"id" => id}, socket) do
    case socket.assigns.selected do
      %Content.Pastille{} = pastille ->
        contenu = Content.get_contenu!(pastille.id, String.to_integer(to_string(id)))

        {:noreply,
         socket
         |> assign(:modal, :recherche)
         |> assign(:cible, contenu)
         |> assign(:form_recherche, to_form(%{"prompt" => ""}, as: :recherche))}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("submit_recherche", %{"recherche" => params}, socket) do
    user = socket.assigns.current_user
    contenu = socket.assigns.cible
    prompt = String.trim(to_string(params["prompt"] || ""))

    with %Content.Pastille{} = pastille <- socket.assigns.selected,
         %Content.Contenu{} = contenu <- contenu,
         true <- prompt != "" do
      full_prompt =
        "Ajoute exactement 1 nouveau contenu. Demande : #{prompt}\n\n" <>
          "Contenu de départ :\nTitre : #{contenu.title}\n\n#{contenu.body}"

      {:ok, _job} =
        Content.create_generation_job(%{
          user_id: user.id,
          pastille_id: pastille.id,
          kind: "contenu",
          prompt: full_prompt,
          inputs: %{
            "more" => true,
            "web" => true,
            "single" => true,
            "source_contenu_id" => contenu.id
          }
        })
        |> tap(fn {:ok, job} -> GenerationQueue.enqueue_plan(job.id, user.id) end)

      {:noreply, socket |> assign(modal: nil, cible: nil) |> load_selected()}
    else
      _ ->
        {:noreply, put_flash(socket, :error, "Prompt obligatoire.")}
    end
  end

  def handle_event("open_new_fiche", _params, socket) do
    case socket.assigns.selected do
      %Content.Pastille{kind: "fiches"} ->
        {:noreply,
         socket
         |> assign(:modal, :nouvelle_fiche)
         |> assign(
           :form_fiche_manuelle,
           to_form(%{"question" => "", "reponse" => ""}, as: :fiche_manuelle)
         )}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event(
        "submit_new_fiche",
        %{"fiche_manuelle" => %{"question" => question, "reponse" => reponse}},
        socket
      ) do
    question = String.trim(to_string(question))
    reponse = String.trim(to_string(reponse))

    with %Content.Pastille{kind: "fiches"} = pastille <- socket.assigns.selected,
         true <- question != "" and reponse != "" do
      position =
        pastille.id
        |> Content.list_fiches()
        |> Enum.map(&(&1.position || 0))
        |> Enum.max(fn -> -1 end)
        |> Kernel.+(1)

      {:ok, _fiche} =
        Content.create_fiche(pastille, %{
          question: question,
          reponse: reponse,
          position: position,
          status: "prete"
        })

      {:noreply, socket |> assign(:modal, nil) |> load_selected()}
    else
      _ ->
        {:noreply, put_flash(socket, :error, "Question et réponse obligatoires.")}
    end
  end

  def handle_event("submit_ca", %{"ca" => params}, socket) do
    user = socket.assigns.current_user
    contenu = socket.assigns.cible

    attrs = %{kind: "fiches", status: "en_cours", name: String.trim(params["name"])}

    case Content.create_pastille(user, attrs) do
      {:ok, pastille} ->
        {:ok, _job} =
          Content.create_generation_job(%{
            user_id: user.id,
            pastille_id: pastille.id,
            kind: "fiches",
            prompt: params["prompt"],
            inputs: %{"contenu_id" => contenu.id}
          })
          |> tap(fn {:ok, job} -> GenerationQueue.enqueue_plan(job.id, user.id) end)

        {:noreply,
         socket
         |> assign(modal: nil, cible: nil)
         |> load_pastilles()
         |> push_patch(to: ~p"/?pastille=#{pastille.id}")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Nom obligatoire.")}
    end
  end

  def handle_event("reveal", _params, socket) do
    {:noreply, assign(socket, :revealed, true)}
  end

  def handle_event("rate", %{"rating" => rating}, socket) do
    with %Content.Fiche{} = fiche <- socket.assigns.fiche,
         true <- socket.assigns.revealed,
         {:ok, atom} <- rating_atom(rating) do
      {:ok, _} = Content.rate_fiche(fiche, atom)
      {:noreply, socket |> load_selected() |> assign(:revealed, false)}
    else
      _ -> {:noreply, socket}
    end
  end

  ## PubSub

  @impl true
  def handle_info({:pastille_updated, _pastille_id}, socket) do
    {:noreply, socket |> load_pastilles() |> load_selected()}
  end

  ## Helpers

  defp selected_id(%{id: id}), do: id
  defp selected_id(_), do: nil

  defp youtube_feed_url(input) when is_binary(input) do
    value = String.trim(input)

    cond do
      value == "" ->
        nil

      match = Regex.run(~r/channel_id=([\w-]+)/, value) ->
        "https://www.youtube.com/feeds/videos.xml?channel_id=#{Enum.at(match, 1)}"

      match = Regex.run(~r{/channel/([\w-]+)}, value) ->
        "https://www.youtube.com/feeds/videos.xml?channel_id=#{Enum.at(match, 1)}"

      Regex.match?(~r/^UC[\w-]{10,}$/, value) ->
        "https://www.youtube.com/feeds/videos.xml?channel_id=#{value}"

      true ->
        nil
    end
  end

  defp youtube_feed_url(_), do: nil

  defp assign_forms(socket) do
    socket
    |> assign(:form_creer, to_form(%{"name" => "", "prompt" => "", "links" => ""}, as: :creer))
    |> assign(
      :form_apprendre,
      to_form(%{"name" => "", "prompt" => "", "links" => ""}, as: :apprendre)
    )
    |> assign(:form_flux, to_form(%{"youtube_id" => "", "url" => ""}, as: :flux))
    |> assign(:flux_mode, "youtube")
    |> assign(:form_ca, to_form(%{"name" => "", "prompt" => ""}, as: :ca))
    |> assign(:form_recherche, to_form(%{"prompt" => ""}, as: :recherche))
    |> assign(
      :form_fiche_manuelle,
      to_form(%{"question" => "", "reponse" => ""}, as: :fiche_manuelle)
    )
  end

  defp parse_id(nil), do: nil

  defp parse_id(id) do
    case Integer.parse(to_string(id)) do
      {n, _} -> n
      :error -> nil
    end
  end

  defp load_pastilles(socket) do
    assign(socket, :pastilles, Content.list_pastilles(socket.assigns.current_user.id))
  end

  defp select_pastille(socket, id) do
    socket
    |> assign(:selected, %{id: id})
    |> assign(:contenu_playing, MapSet.new())
    |> assign(:card_index, 0)
    |> assign(:contenus_limit, @contenus_page_size)
    |> load_selected()
  end

  defp current_contenu(contenus, index) when is_list(contenus) and is_integer(index) do
    Enum.at(contenus, index)
  end

  defp current_contenu(_, _), do: nil

  defp assign_focus_contenu(socket, contenu_param) do
    contenu_id = parse_id(contenu_param)

    focus =
      case socket.assigns.selected do
        %Content.Pastille{id: pastille_id, kind: kind}
        when kind != "fiches" and not is_nil(contenu_id) ->
          Content.get_contenu(pastille_id, contenu_id)

        _ ->
          nil
      end

    assign(socket, :focus_contenu, focus)
  end

  defp filtered_pastilles(pastilles, query) do
    q = query |> to_string() |> String.trim() |> String.downcase()

    if q == "" do
      pastilles
    else
      Enum.filter(pastilles, &String.contains?(String.downcase(&1.name || ""), q))
    end
  end

  defp load_selected(socket) do
    user_id = socket.assigns.current_user.id

    case socket.assigns.selected do
      nil ->
        socket

      %{id: id} ->
        pastille = Content.get_pastille!(user_id, id)
        contenus_total = if pastille.kind != "fiches", do: Content.count_contenus(id), else: 0

        limit =
          if socket.assigns.desktop and pastille.kind != "fiches" do
            max(contenus_total, 1)
          else
            socket.assigns.contenus_limit
          end

        contenus =
          if pastille.kind != "fiches" do
            Content.list_contenus(id, limit: limit, offset: 0)
          else
            []
          end

        card_index =
          if pastille.kind == "fiches" do
            0
          else
            min(socket.assigns.card_index, max(contenus_total - 1, 0))
          end

        search_states =
          if pastille.kind != "fiches", do: Content.search_states(id), else: %{}

        provenances =
          if pastille.kind != "fiches", do: Content.contenu_provenances(id), else: %{}

        socket
        |> assign(:selected, pastille)
        |> assign(:contenus_total, contenus_total)
        |> assign(:contenus_limit, limit)
        |> assign(:card_index, card_index)
        |> assign(:contenus, contenus)
        |> assign(:search_states, search_states)
        |> assign(:provenances, provenances)
        |> assign(:due_count, if(pastille.kind == "fiches", do: Content.due_count(id), else: 0))
        |> assign(
          :pending_count,
          if(pastille.kind == "fiches", do: Content.pending_fiches_count(id), else: 0)
        )
        |> assign(
          :next_pending,
          if(pastille.kind == "fiches", do: Content.next_pending_fiche(id), else: nil)
        )
        |> assign(
          :total_fiches,
          if(pastille.kind == "fiches", do: Content.fiches_count(id), else: 0)
        )
        |> then(fn socket ->
          fiche =
            if pastille.kind == "fiches",
              do: Content.due_fiches(id, 1) |> List.first(),
              else: nil

          assign(socket, :fiche, fiche)
        end)
    end
  end

  defp contenu_tab(tabs, id), do: Map.get(tabs, id, "texte")

  @youtube_hosts ~w(youtube.com www.youtube.com m.youtube.com music.youtube.com youtu.be www.youtu.be)

  # Vrai si la source du contenu pointe vers une vidéo YouTube.
  defp contenu_youtube?(%Content.Contenu{source_url: url}) when is_binary(url) do
    case URI.parse(url).host do
      nil -> false
      host -> host in @youtube_hosts or String.ends_with?(host, ".youtube.com")
    end
  end

  defp contenu_youtube?(_), do: false

  defp contenu_youtube_shorts?(%Content.Contenu{source_url: url}) when is_binary(url),
    do: String.contains?(url, "/shorts/")

  defp contenu_youtube_shorts?(_), do: false

  defp youtube_video_id(url) when is_binary(url) do
    case Regex.run(
           ~r/(?:youtube\.com\/watch\?(?:.*&)?v=|youtu\.be\/|youtube\.com\/shorts\/|youtube\.com\/embed\/)([\w-]{11})/,
           url
         ) do
      [_, id] -> id
      _ -> nil
    end
  end

  defp youtube_video_id(_), do: nil

  # Pour les Shorts, la miniature 16:9 (`hqdefault`) est pillarboxée avec des
  # bandes floues ; `oar2` donne l'image verticale d'origine, sans bandes.
  defp contenu_image_url(%Content.Contenu{image_url: image_url, source_url: url} = c) do
    cond do
      contenu_youtube_shorts?(c) ->
        case youtube_video_id(url) do
          nil -> image_url
          id -> "https://i.ytimg.com/vi/#{id}/oar2.jpg"
        end

      is_nil(image_url) and contenu_youtube?(c) ->
        case youtube_video_id(url) do
          nil -> nil
          id -> "https://i.ytimg.com/vi/#{id}/hqdefault.jpg"
        end

      true ->
        image_url
    end
  end

  defp contenu_figure_url(%Content.Contenu{figure_media: %Content.Media{} = media}),
    do: Content.media_url(media)

  defp contenu_figure_url(_), do: nil

  defp store_files(socket) do
    dir = Path.join([:code.priv_dir(:scrollcards), "static", "uploads"])
    File.mkdir_p!(dir)

    consume_uploaded_entries(socket, :files, fn %{path: path}, entry ->
      name = "#{entry.uuid}-#{Path.basename(entry.client_name)}"
      File.cp!(path, Path.join(dir, name))
      {:ok, "/uploads/#{name}"}
    end)
  end

  defp matiere_key("creer"), do: :matiere_creer
  defp matiere_key("apprendre"), do: :matiere_apprendre

  defp more_form(web \\ false), do: to_form(%{"prompt" => "", "web" => web}, as: :more)

  # La case « Chercher sur le web » n'a de sens que si la pastille a déjà une
  # matière (documents stockés, lien/fichier d'origine ou sources web déjà récupérées).
  defp pastille_has_documents?(%Content.Pastille{} = pastille) do
    stored = match?(%{"list" => [_ | _]}, pastille.documents)

    stored or
      Enum.any?(Content.job_inputs(pastille.id), fn inputs ->
        is_map(inputs) and
          ((is_list(inputs["links"]) and inputs["links"] != []) or
             (is_list(inputs["files"]) and inputs["files"] != []) or
             (is_list(inputs["sources"]) and inputs["sources"] != []))
      end)
  end

  defp pastille_has_documents?(_), do: false

  defp build_items(%Content.Pastille{id: id, kind: "fiches"}) do
    rows =
      id
      |> Content.list_fiches()
      |> Enum.map(fn f ->
        %{kind: "fiche", id: f.id, title: f.question, sub: f.reponse, source_url: nil}
      end)

    %{title: "Fiches", empty: "Aucune fiche.", rows: rows}
  end

  defp build_items(%Content.Pastille{id: id}) do
    rows =
      id
      |> Content.list_contenus()
      |> Enum.map(fn c ->
        %{kind: "contenu", id: c.id, title: c.title, sub: nil, source_url: c.source_url}
      end)

    %{title: "Contenus", empty: "Aucun contenu.", rows: rows}
  end

  defp build_settings(%Content.Pastille{} = pastille) do
    job = Content.latest_job(pastille.id)
    prompt_job = Content.original_job(pastille.id) || job
    inputs = (job && job.inputs) || %{}

    items =
      case pastille.kind do
        "fiches" ->
          Content.list_fiches(pastille.id)
          |> Enum.map(
            &%{
              id: &1.id,
              kind: "fiche",
              title: &1.question,
              status: &1.status,
              source_url: &1.source_url
            }
          )

        _ ->
          Content.list_contenus(pastille.id)
          |> Enum.map(
            &%{
              id: &1.id,
              kind: "contenu",
              title: &1.title,
              status: &1.status,
              source_url: &1.source_url
            }
          )
      end

    %{
      name: pastille.name,
      kind: pastille.kind,
      status: pastille.status,
      source: settings_source(pastille, inputs),
      prompt: (prompt_job && prompt_job.prompt) || "",
      sources: inputs["sources"] || [],
      items: items
    }
  end

  defp settings_source(%{kind: "flux", url: url}, _inputs) when is_binary(url) and url != "",
    do: url

  defp settings_source(_pastille, inputs) do
    cond do
      is_list(inputs["links"]) and inputs["links"] != [] -> List.first(inputs["links"])
      is_list(inputs["files"]) and inputs["files"] != [] -> List.first(inputs["files"])
      inputs["contenu_id"] -> "article ##{inputs["contenu_id"]}"
      true -> "—"
    end
  end

  # Un seul élément de matière : un fichier local OU un lien externe.
  defp links_from(params, files) do
    link = String.trim(to_string(params["link"] || ""))

    cond do
      files != [] -> []
      link != "" -> [link]
      true -> []
    end
  end

  defp rating_atom("again"), do: {:ok, :again}
  defp rating_atom("hard"), do: {:ok, :hard}
  defp rating_atom("good"), do: {:ok, :good}
  defp rating_atom("easy"), do: {:ok, :easy}
  defp rating_atom(_), do: :error

  defp initial(name), do: name |> to_string() |> String.first() |> to_string() |> String.upcase()

  ## Composant matière : UN seul élément (fichier local ou lien externe), avec un x

  attr :kind, :string, required: true
  attr :matiere, :any, required: true
  attr :file_class, :string, required: true
  attr :upload, :any, required: true

  defp matiere(assigns) do
    ~H"""
    <div class="mb-4">
      <span class="mb-1.5 block text-xs text-zinc-500">
        Matière (un seul : fichier local ou lien)
      </span>

      <div class="flex gap-2">
        <label
          id={"pick-file-#{@kind}"}
          class={[
            "flex-1 cursor-pointer rounded-xl border border-white/10 bg-white/[0.04] px-3 py-2 text-center text-xs text-zinc-200 transition hover:bg-white/[0.08]",
            (@matiere == :link or @upload.entries != []) && "hidden"
          ]}
        >
          Fichier local <.live_file_input upload={@upload} class="hidden" />
        </label>
        <button
          type="button"
          id={"add-link-#{@kind}"}
          phx-click="add_link"
          phx-value-kind={@kind}
          class={[
            "flex-1 rounded-xl border border-white/10 bg-white/[0.04] px-3 py-2 text-xs text-zinc-200 transition hover:bg-white/[0.08]",
            (@matiere == :link or @upload.entries != []) && "hidden"
          ]}
        >
          Lien externe
        </button>
      </div>

      <div
        :for={e <- @upload.entries}
        class="mt-2 flex items-center justify-between gap-2 rounded-xl bg-white/[0.04] px-3 py-2 text-xs text-zinc-300"
      >
        <span class="truncate">{e.client_name}</span>
        <button
          type="button"
          id={"remove-file-#{@kind}"}
          phx-click="cancel_upload"
          phx-value-ref={e.ref}
          class="shrink-0 rounded-lg p-1 text-zinc-500 transition hover:bg-white/10 hover:text-rose-300"
          aria-label="Supprimer"
        >
          <.icon name="hero-x-mark" class="size-4" />
        </button>
      </div>

      <p
        :if={@matiere == nil and @upload.entries == []}
        class="mt-1.5 text-[11px] leading-snug text-zinc-600"
      >
        Aucune matière : une recherche web sera faite automatiquement si le prompt est rempli.
      </p>

      <div :if={@matiere == :link} class="mt-2 flex items-center gap-2">
        <input
          type="url"
          name="link"
          placeholder="https://…"
          class="w-full rounded-xl border border-white/10 bg-white/[0.04] px-3 py-2 text-xs text-zinc-100 placeholder:text-zinc-600 focus:border-emerald-400/50 focus:outline-none"
        />
        <button
          type="button"
          id={"remove-link-#{@kind}"}
          phx-click="remove_link"
          phx-value-kind={@kind}
          class="shrink-0 rounded-lg p-1.5 text-zinc-500 transition hover:bg-white/10 hover:text-rose-300"
          aria-label="Supprimer"
        >
          <.icon name="hero-x-mark" class="size-4" />
        </button>
      </div>
    </div>
    """
  end

  attr :c, :any, required: true
  attr :playing, :any, required: true
  attr :tabs, :map, required: true
  attr :fig_pending, :any, required: true
  attr :search_states, :map, default: %{}
  attr :provenances, :map, default: %{}
  attr :desktop, :boolean, default: false

  defp contenu_card(assigns) do
    ~H"""
    <article
      id={"contenu-#{@c.id}"}
      phx-hook="Need"
      data-id={@c.id}
      data-kind="contenu"
      class="rounded-3xl border border-white/10 bg-white/[0.03] p-5 lg:p-6"
    >
      <h2 class="text-base leading-snug font-semibold text-zinc-100 lg:text-lg">
        {@c.title}
      </h2>

      <%= if contenu_youtube?(@c) do %>
        <div
          id={"contenu-youtube-#{@c.id}"}
          class="mt-3 aspect-video max-h-[500px] w-full overflow-hidden rounded-2xl border border-white/10 bg-black"
        >
          <%= if MapSet.member?(@playing, @c.id) do %>
            <iframe
              id={"contenu-youtube-player-#{@c.id}"}
              src={"https://www.youtube-nocookie.com/embed/#{youtube_video_id(@c.source_url)}?autoplay=1&rel=0"}
              title={@c.title}
              class="h-full w-full"
              allow="accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; picture-in-picture; web-share"
              referrerpolicy="strict-origin-when-cross-origin"
              allowfullscreen
            ></iframe>
          <% else %>
            <button
              type="button"
              id={"contenu-youtube-play-#{@c.id}"}
              phx-click="play_youtube"
              phx-value-id={@c.id}
              class="group relative block h-full w-full"
              aria-label="Lire la vidéo"
            >
              <img
                id={"contenu-image-#{@c.id}"}
                src={contenu_image_url(@c)}
                alt=""
                loading="lazy"
                referrerpolicy="no-referrer"
                class={[
                  "h-full w-full transition duration-300 group-hover:scale-[1.02]",
                  if(contenu_youtube_shorts?(@c), do: "object-contain", else: "object-cover")
                ]}
              />
              <span class="pointer-events-none absolute inset-0 flex items-center justify-center">
                <span class="flex size-14 items-center justify-center rounded-full bg-black/60 shadow-lg backdrop-blur-sm transition group-hover:bg-red-600/85">
                  <.icon name="hero-play-solid" class="size-7 translate-x-0.5 text-white" />
                </span>
              </span>
            </button>
          <% end %>
        </div>
      <% else %>
        <div class="mt-3 flex flex-col gap-4 lg:flex-row lg:items-start lg:gap-6">
          <div class="min-w-0 flex-1">
            <%= if @c.status == "prete" do %>
              <div id={"contenu-tabs-#{@c.id}"} class="flex items-center justify-center gap-2">
                <button
                  type="button"
                  id={"contenu-tab-texte-#{@c.id}"}
                  phx-click="contenu_tab"
                  phx-value-id={@c.id}
                  phx-value-tab="texte"
                  class={[
                    "rounded-full px-3 py-1 text-[11px] font-medium transition",
                    contenu_tab(@tabs, @c.id) == "texte" && "bg-white text-zinc-900",
                    contenu_tab(@tabs, @c.id) != "texte" &&
                      "border border-white/10 text-zinc-400 hover:text-zinc-200"
                  ]}
                >
                  Texte
                </button>
                <button
                  type="button"
                  id={"contenu-tab-dessin-#{@c.id}"}
                  phx-click="contenu_tab"
                  phx-value-id={@c.id}
                  phx-value-tab="dessin"
                  class={[
                    "rounded-full px-3 py-1 text-[11px] font-medium transition",
                    contenu_tab(@tabs, @c.id) == "dessin" && "bg-white text-zinc-900",
                    contenu_tab(@tabs, @c.id) != "dessin" &&
                      "border border-white/10 text-zinc-400 hover:text-zinc-200"
                  ]}
                >
                  Dessin
                </button>
              </div>
            <% end %>

            <%= if contenu_tab(@tabs, @c.id) == "dessin" and @c.status == "prete" do %>
              <div
                id={"contenu-figure-box-#{@c.id}"}
                class="mt-3 h-[58vh] max-h-[500px] min-h-[320px] overflow-hidden rounded-xl bg-zinc-950/40"
              >
                <%= cond do %>
                  <% contenu_figure_url(@c) -> %>
                    <img
                      id={"contenu-figure-img-#{@c.id}"}
                      src={contenu_figure_url(@c)}
                      alt="Schéma explicatif"
                      class="block h-full w-full object-contain"
                    />
                  <% MapSet.member?(@fig_pending, @c.id) -> %>
                    <p
                      id={"contenu-figure-pending-#{@c.id}"}
                      class="flex h-full items-center justify-center text-xs text-zinc-500"
                    >
                      Dessin en cours…
                    </p>
                  <% true -> %>
                    <button
                      type="button"
                      id={"contenu-figure-generate-#{@c.id}"}
                      phx-click="generate_contenu_figure"
                      phx-value-id={@c.id}
                      class="flex h-full w-full items-center justify-center gap-2 text-sm font-medium text-zinc-300 transition hover:bg-white/[0.03] hover:text-emerald-300"
                    >
                      Générer le dessin
                    </button>
                <% end %>
              </div>
            <% else %>
              <div class="mt-3 h-[58vh] max-h-[500px] min-h-[320px] overflow-y-auto pr-1">
                <%= if @c.status == "en_cours" do %>
                  <div class="space-y-2" aria-hidden="true">
                    <div class="h-3 w-full animate-pulse rounded bg-white/5"></div>
                    <div class="h-3 w-11/12 animate-pulse rounded bg-white/5"></div>
                    <div class="h-3 w-9/12 animate-pulse rounded bg-white/5"></div>
                  </div>
                <% else %>
                  <p class="text-[15px] leading-relaxed whitespace-pre-line text-zinc-400">
                    {@c.body}
                  </p>
                <% end %>
              </div>
            <% end %>
          </div>

          <a
            :if={@c.image_url}
            id={"contenu-image-link-#{@c.id}"}
            href={@c.source_url || "#"}
            target="_blank"
            rel="noopener noreferrer"
            class="order-first block shrink-0 overflow-hidden rounded-2xl border border-white/10 bg-zinc-950/40 lg:order-none lg:w-72 xl:w-80"
          >
            <img
              id={"contenu-image-#{@c.id}"}
              src={contenu_image_url(@c)}
              alt=""
              loading="lazy"
              referrerpolicy="no-referrer"
              class="aspect-video w-full object-cover transition duration-300 hover:scale-[1.03]"
            />
          </a>
        </div>
      <% end %>

      <div class="mt-5 flex flex-wrap items-center justify-between gap-2">
        <div class="flex min-w-0 items-center gap-2">
          <a
            :if={@c.source_url}
            href={@c.source_url}
            target="_blank"
            rel="noopener"
            class="text-xs text-zinc-500 underline underline-offset-2 transition hover:text-zinc-300"
          >
            source ↗
          </a>
          <%= if prov = Map.get(@provenances, @c.id) do %>
            <button
              type="button"
              id={"provenance-#{@c.id}"}
              phx-click="open_contenu"
              phx-value-id={prov.id}
              class="max-w-56 truncate rounded-full bg-white/5 px-2.5 py-1 text-[11px] text-zinc-400 transition hover:bg-white/10 hover:text-zinc-200"
            >
              Provenance : {prov.title}
            </button>
          <% end %>
        </div>
        <div class="ml-auto flex items-center gap-2">
          <%= case Map.get(@search_states, @c.id) do %>
            <% :pending -> %>
              <button
                type="button"
                id={"reponse-#{@c.id}"}
                disabled
                class="flex items-center gap-1.5 rounded-full bg-white/5 px-3.5 py-1.5 text-xs font-medium text-zinc-400"
              >
                <span class="size-3 animate-spin rounded-full border-2 border-zinc-500 border-t-emerald-300"></span>
                Réponse…
              </button>
            <% {:ready, cible_id} -> %>
              <button
                type="button"
                id={"reponse-#{@c.id}"}
                phx-click="open_contenu"
                phx-value-id={cible_id}
                class="rounded-full bg-emerald-400/15 px-3.5 py-1.5 text-xs font-medium text-emerald-300 transition hover:bg-emerald-400/25"
              >
                Réponse
              </button>
            <% _ -> %>
          <% end %>
          <%= if @desktop do %>
            <button
              :if={@c.status == "prete"}
              id={"apprendre-ca-#{@c.id}"}
              phx-click="apprendre_ca"
              phx-value-id={@c.id}
              class="rounded-2xl bg-emerald-400 px-6 py-3 text-sm font-semibold text-zinc-950 transition hover:bg-emerald-300"
            >
              Apprendre ça
            </button>
            <details class="relative" id={"card-menu-#{@c.id}"}>
              <summary
                class="flex size-9 cursor-pointer list-none items-center justify-center rounded-full border border-white/10 bg-white/5 text-zinc-300 transition hover:bg-white/10"
                aria-label="Actions"
              >
                <.icon name="hero-ellipsis-horizontal" class="size-5" />
              </summary>
              <div class="absolute right-0 bottom-11 z-10 w-48 rounded-2xl border border-white/10 bg-zinc-900 p-1.5 shadow-xl">
                <button
                  :if={@c.status == "prete"}
                  type="button"
                  id={"chercher-internet-#{@c.id}"}
                  phx-click="chercher_internet"
                  phx-value-id={@c.id}
                  class="block w-full rounded-xl px-3 py-2 text-left text-xs text-zinc-200 transition hover:bg-white/5"
                >
                  Chercher sur internet
                </button>
                <button
                  type="button"
                  id={"supprimer-contenu-#{@c.id}"}
                  phx-click="delete_item"
                  phx-value-kind="contenu"
                  phx-value-id={@c.id}
                  class="block w-full rounded-xl px-3 py-2 text-left text-xs text-rose-300 transition hover:bg-white/5"
                >
                  Supprimer
                </button>
              </div>
            </details>
          <% else %>
            <button
              type="button"
              id={"supprimer-contenu-#{@c.id}"}
              phx-click="delete_item"
              phx-value-kind="contenu"
              phx-value-id={@c.id}
              class="rounded-full px-3 py-1.5 text-xs font-medium text-zinc-500 transition hover:bg-white/5 hover:text-rose-300"
            >
              Supprimer
            </button>
            <button
              :if={@c.status == "prete"}
              id={"chercher-internet-#{@c.id}"}
              phx-click="chercher_internet"
              phx-value-id={@c.id}
              class="rounded-full bg-white/5 px-3.5 py-1.5 text-xs font-medium text-zinc-200 transition hover:bg-white/10"
            >
              Chercher sur internet
            </button>
            <button
              :if={@c.status == "prete"}
              id={"apprendre-ca-#{@c.id}"}
              phx-click="apprendre_ca"
              phx-value-id={@c.id}
              class="rounded-full bg-white/5 px-3.5 py-1.5 text-xs font-medium text-zinc-200 transition hover:bg-white/10"
            >
              Apprendre ça
            </button>
          <% end %>
        </div>
      </div>
    </article>
    """
  end

  ## Render

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      flash={@flash}
      current_scope={@current_user}
      user_menu_open={@user_menu_open}
      hide_header={@desktop}
    >
      <div id="viewport-hook" phx-hook="Viewport" class="hidden"></div>

      <div class={[
        "w-full",
        if(@desktop, do: "mx-auto flex max-w-[1180px] items-start gap-6", else: "")
      ]}>
        <div class={[
          if(@desktop,
            do: "desktop-sidebar sticky top-3 flex w-64 shrink-0 flex-col gap-3",
            else: "w-full"
          )
        ]}>
          <div :if={@desktop} class="flex items-center gap-2 px-1">
            <span class="size-3 rounded-full bg-emerald-400"></span>
            <span class="text-sm font-semibold tracking-tight text-zinc-100">Scrollcards</span>
          </div>

          <div :if={@desktop} class="flex flex-col items-end gap-1.5 px-1">
            <div class="flex items-center gap-2">
              <img
                src={Layouts.user_avatar(@current_user)}
                alt=""
                class="size-8 rounded-full border border-white/10 object-cover"
              />
              <button
                type="button"
                id="user-avatar-random"
                phx-click="random_user_avatar"
                class="rounded-full bg-white/5 px-2.5 py-1 text-[11px] font-medium text-zinc-300 transition hover:bg-white/10"
              >
                Aléatoire
              </button>
            </div>
            <form action="/logout" method="post">
              <input
                type="hidden"
                name="_csrf_token"
                value={Plug.CSRFProtection.get_csrf_token()}
              />
              <button
                type="submit"
                id="user-logout"
                class="text-[11px] text-zinc-500 transition hover:text-zinc-200"
              >
                Déconnexion
              </button>
            </form>
          </div>

          <form
            :if={@desktop}
            id="source-search-form"
            phx-change="search_sources"
            phx-submit="search_sources"
          >
            <input
              type="search"
              id="source-search"
              name="q"
              value={@source_query}
              phx-debounce="150"
              placeholder="Chercher une source..."
              class="w-full rounded-xl border border-white/10 bg-white/[0.04] px-3 py-2 text-xs text-zinc-100 placeholder:text-zinc-500 focus:border-emerald-400/50 focus:outline-none"
            />
          </form>

          <div
            id="pastille-bar"
            phx-hook="ScrollTop"
            data-selected={selected_id(@selected)}
            class={[
              if(@desktop,
                do: "flex min-h-0 flex-1 flex-col gap-1 overflow-y-auto pr-1",
                else: "flex items-start gap-4 overflow-x-auto px-1 pt-1 pb-4"
              )
            ]}
          >
            <button
              :if={not @desktop}
              id="plus-btn"
              phx-click="menu"
              class="flex shrink-0 flex-col items-center gap-1.5"
              aria-label="Ajouter"
            >
              <span class="flex size-14 items-center justify-center rounded-full border border-dashed border-white/25 text-xl text-zinc-400 transition hover:border-emerald-400/60 hover:text-emerald-300">
                <.icon name="hero-plus" class="size-6" />
              </span>
              <span class="w-16 text-center text-[11px] text-transparent" aria-hidden="true">
                Ajouter
              </span>
            </button>

            <button
              :for={p <- filtered_pastilles(@pastilles, @source_query)}
              id={"pastille-#{p.id}"}
              phx-click="select"
              phx-value-id={p.id}
              class={[
                if(@desktop,
                  do:
                    "flex w-full shrink-0 items-center gap-3 rounded-2xl px-2 py-2 text-left transition",
                  else: "flex shrink-0 flex-col items-center gap-1.5"
                ),
                if((@desktop and @selected) && @selected.id == p.id, do: "bg-white/[0.07]", else: "")
              ]}
              title={p.name}
            >
              <span class={[
                "flex shrink-0 items-center justify-center overflow-hidden rounded-full font-semibold transition",
                if(@desktop, do: "size-9 text-sm", else: "size-14 text-base"),
                if(@selected && @selected.id == p.id,
                  do:
                    if(@desktop,
                      do: "bg-emerald-400/15 text-emerald-300 ring-1 ring-emerald-400/40",
                      else: "bg-emerald-400 text-zinc-950 ring-4 ring-emerald-400/20"
                    ),
                  else: "border border-white/10 bg-white/5 text-zinc-300 hover:bg-white/10"
                )
              ]}>
                <img
                  :if={p.avatar_url}
                  src={p.avatar_url}
                  alt=""
                  class="size-full object-cover"
                />
                <span :if={is_nil(p.avatar_url)}>{initial(p.name)}</span>
              </span>
              <span class={[
                if(@desktop,
                  do: "min-w-0 flex-1 truncate text-sm",
                  else: "w-16 truncate text-center text-[11px]"
                ),
                if(@selected && @selected.id == p.id, do: "text-zinc-100", else: "text-zinc-500")
              ]}>
                {p.name}
              </span>
            </button>
          </div>

          <button
            :if={@desktop}
            id="add-source-btn"
            type="button"
            phx-click="menu"
            class="flex w-full shrink-0 items-center justify-center gap-2 rounded-2xl border border-dashed border-white/20 px-3 py-2.5 text-xs text-zinc-400 transition hover:border-emerald-400/50 hover:text-emerald-300"
          >
            + Ajouter une source
          </button>
        </div>

        <main class={[if(@desktop, do: "min-w-0 flex-1", else: "w-full")]}>
          <%= if @desktop do %>
            <div
              id="desktop-topbar"
              class="mb-3 flex items-center justify-between gap-3 border-b border-white/10 pb-3"
            >
              <span class="min-w-0 flex-1 truncate text-xs text-zinc-500">
                <%= if @selected do %>
                  {@selected.name} ·
                  <%= if @selected.kind == "fiches" do %>
                    {@total_fiches} fiche(s)
                  <% else %>
                    {min(@card_index + 1, max(@contenus_total, 1))} sur {@contenus_total}
                  <% end %>
                <% else %>
                  <span class="tracking-widest uppercase">Main</span>
                <% end %>
              </span>
              <div class="flex shrink-0 items-center gap-1">
                <button
                  :if={@selected}
                  id="desktop-items-btn"
                  type="button"
                  phx-click="open_items"
                  class="flex size-9 items-center justify-center rounded-full text-zinc-400 transition hover:bg-white/5 hover:text-zinc-100"
                  title="Contenus"
                  aria-label="Contenus"
                >
                  <.icon name="hero-list-bullet" class="size-5" />
                </button>
                <button
                  id="desktop-add-btn"
                  type="button"
                  phx-click="menu"
                  class="flex size-9 items-center justify-center rounded-full text-zinc-400 transition hover:bg-white/5 hover:text-zinc-100"
                  title="Ajouter une source"
                  aria-label="Ajouter une source"
                >
                  <.icon name="hero-plus" class="size-5" />
                </button>
                <button
                  :if={@selected}
                  id="desktop-delete-btn"
                  type="button"
                  phx-click="open_delete"
                  class="flex size-9 items-center justify-center rounded-full text-zinc-400 transition hover:bg-white/5 hover:text-amber-300"
                  title="Supprimer"
                  aria-label="Supprimer"
                >
                  <.icon name="hero-trash" class="size-5" />
                </button>
                <button
                  id="desktop-fullscreen-btn"
                  type="button"
                  phx-hook="Fullscreen"
                  class="flex size-9 items-center justify-center rounded-full text-zinc-400 transition hover:bg-white/5 hover:text-zinc-100"
                  title="Plein écran"
                  aria-label="Plein écran"
                >
                  <.icon name="hero-arrows-pointing-out" class="size-5" />
                </button>
                <button
                  :if={@selected}
                  id="desktop-settings-btn"
                  type="button"
                  phx-click="open_settings"
                  class="flex size-9 items-center justify-center rounded-full text-zinc-400 transition hover:bg-white/5 hover:text-zinc-100"
                  title="Réglages"
                  aria-label="Réglages"
                >
                  <.icon name="hero-cog-6-tooth" class="size-5" />
                </button>
              </div>
            </div>
          <% end %>

          <%= if @selected do %>
            <%= if not @desktop do %>
              <div
                id="pastille-meta"
                class="mx-auto mb-3 flex w-full max-w-[68rem] items-center justify-between gap-2 px-1 text-xs text-zinc-500"
              >
                <span id="items-count" class="truncate">
                  <button
                    id="items-btn"
                    phx-click="open_items"
                    class="rounded-full px-2.5 py-1 transition hover:bg-white/5 hover:text-emerald-300"
                  >
                    <%= if @selected.kind == "fiches" do %>
                      {@total_fiches} fiche(s)
                    <% else %>
                      {@contenus_total} contenu(s)
                    <% end %>
                  </button>
                </span>

                <div class="flex shrink-0 items-center gap-1">
                  <button
                    :if={@selected.kind == "fiches"}
                    id="new-fiche-btn"
                    phx-click="open_new_fiche"
                    class="rounded-full px-2.5 py-1 transition hover:bg-white/5 hover:text-emerald-300"
                  >
                    + Fiche
                  </button>
                  <button
                    :if={@selected.kind in ["fiches", "contenu"]}
                    id="more-btn"
                    phx-click="open_more"
                    class="rounded-full px-2.5 py-1 transition hover:bg-white/5 hover:text-emerald-300"
                  >
                    + Ajouter
                  </button>
                  <button
                    id="settings-btn"
                    phx-click="open_settings"
                    class="rounded-full px-2.5 py-1 transition hover:bg-white/5 hover:text-zinc-300"
                  >
                    Réglages
                  </button>
                  <button
                    id="delete-btn"
                    phx-click="open_delete"
                    class="rounded-full px-2.5 py-1 transition hover:bg-white/5 hover:text-amber-300"
                  >
                    Supprimer
                  </button>
                </div>
              </div>
            <% end %>
          <% end %>

          <%!-- Zone principale --%>
          <%= cond do %>
            <% is_nil(@selected) -> %>
              <div
                id="empty-state"
                class="mt-16 flex flex-col items-center gap-2 text-center text-zinc-500"
              >
                <p class="text-sm">Rien pour l'instant.</p>
                <p class="text-xs">
                  Appuie sur + pour suivre un flux, créer du contenu ou apprendre un truc.
                </p>
              </div>
            <% @selected.status == "en_cours" -> %>
              <div id="pastille-en-cours" class="mt-20 flex flex-col items-center gap-3 text-center">
                <span class="size-2.5 animate-pulse rounded-full bg-emerald-400"></span>
                <p class="text-sm text-zinc-300">Génération en cours…</p>
                <p class="text-xs text-zinc-500">{@selected.name}</p>
              </div>
            <% @selected.status == "erreur" -> %>
              <div id="pastille-erreur" class="mt-20 text-center text-sm text-rose-300">
                Erreur pendant la récupération de cette pastille.
              </div>
            <% @selected.kind == "fiches" -> %>
              <div id="fiche-zone" class="mx-auto w-full max-w-[68rem] px-1">
                <div
                  :if={@fiche}
                  id={"need-fiche-#{@fiche.id}"}
                  phx-hook="Need"
                  data-immediate="true"
                  data-id={@fiche.id}
                  data-kind="fiche"
                  class="hidden"
                >
                </div>

                <div class="mb-3 flex items-center justify-between text-xs text-zinc-500">
                  <span class="truncate pr-2">{@selected.name}</span>
                  <span class="shrink-0">{@due_count} à réviser</span>
                </div>

                <%= if @fiche do %>
                  <div
                    id="fiche-card"
                    phx-hook="Swipe"
                    data-swipe={if @revealed, do: "enabled", else: "off"}
                    class="flex min-h-[52dvh] flex-col rounded-3xl border border-white/10 bg-gradient-to-b from-white/[0.07] to-white/[0.02] p-6"
                  >
                    <span class="text-[11px] font-medium tracking-widest text-emerald-300/80 uppercase">
                      Question
                    </span>
                    <p id="question" class="mt-3 text-2xl leading-snug font-medium text-zinc-50">
                      {@fiche.question}
                    </p>

                    <%= if @revealed do %>
                      <div class="mt-auto pt-6">
                        <div class="h-px w-full bg-white/10"></div>
                        <span class="mt-4 block text-[11px] font-medium tracking-widest text-zinc-500 uppercase">
                          Réponse
                        </span>
                        <p id="reponse" class="mt-2 text-[17px] leading-relaxed text-zinc-200">
                          {@fiche.reponse}
                        </p>
                        <a
                          :if={@fiche.source_url}
                          id="fiche-source"
                          href={@fiche.source_url}
                          target="_blank"
                          rel="noopener noreferrer"
                          class="mt-3 inline-block truncate text-[11px] text-emerald-300/80 underline decoration-emerald-400/20 underline-offset-2"
                        >
                          Source
                        </a>
                      </div>
                    <% else %>
                      <button
                        id="reveal-btn"
                        phx-click="reveal"
                        class="mt-auto w-full rounded-2xl bg-white py-3.5 text-sm font-semibold text-zinc-900 transition hover:bg-zinc-200 active:scale-[0.99]"
                      >
                        Voir la réponse
                      </button>
                    <% end %>
                  </div>

                  <%= if @revealed do %>
                    <div class="mt-4 grid grid-cols-4 gap-2">
                      <button
                        id="rate-again"
                        phx-click="rate"
                        phx-value-rating="again"
                        class="rounded-2xl border border-rose-500/25 bg-rose-500/10 py-2.5 text-xs font-medium text-rose-300 transition hover:bg-rose-500/20"
                      >
                        À revoir
                      </button>
                      <button
                        id="rate-hard"
                        phx-click="rate"
                        phx-value-rating="hard"
                        class="rounded-2xl border border-amber-500/25 bg-amber-500/10 py-2.5 text-xs font-medium text-amber-300 transition hover:bg-amber-500/20"
                      >
                        Difficile
                      </button>
                      <button
                        id="rate-good"
                        phx-click="rate"
                        phx-value-rating="good"
                        class="rounded-2xl border border-emerald-500/25 bg-emerald-500/10 py-2.5 text-xs font-medium text-emerald-300 transition hover:bg-emerald-500/20"
                      >
                        Bien
                      </button>
                      <button
                        id="rate-easy"
                        phx-click="rate"
                        phx-value-rating="easy"
                        class="rounded-2xl border border-sky-500/25 bg-sky-500/10 py-2.5 text-xs font-medium text-sky-300 transition hover:bg-sky-500/20"
                      >
                        Facile
                      </button>
                    </div>
                    <p class="mt-3 text-center text-[11px] text-zinc-600">
                      glisse à gauche = oublié · à droite = su
                    </p>
                  <% end %>
                <% else %>
                  <%= if @pending_count > 0 do %>
                    <div
                      id="fiches-en-cours"
                      class="mt-20 flex flex-col items-center gap-3 text-center"
                    >
                      <div
                        :if={@next_pending}
                        id={"need-next-#{@next_pending.id}"}
                        phx-hook="Need"
                        data-immediate="true"
                        data-id={@next_pending.id}
                        data-kind="fiche"
                      >
                      </div>
                      <span class="size-2.5 animate-pulse rounded-full bg-emerald-400"></span>
                      <p class="text-sm text-zinc-300">Génération des fiches en cours…</p>
                    </div>
                  <% else %>
                    <div
                      id="rien-a-reviser"
                      class="mt-20 flex flex-col items-center gap-2 text-center"
                    >
                      <p class="text-sm text-zinc-300">Tout est révisé pour aujourd'hui.</p>
                      <p class="text-xs text-zinc-500">Reviens plus tard.</p>
                    </div>
                  <% end %>
                <% end %>
              </div>
            <% true -> %>
              <%= if @desktop do %>
                <div id="desktop-reader" class="mx-auto flex w-full max-w-[68rem] flex-col gap-4 pb-8">
                  <div class="flex items-center justify-between">
                    <button
                      type="button"
                      id="card-prev"
                      phx-click="card_prev"
                      class="flex size-9 items-center justify-center rounded-full border border-white/10 bg-white/5 text-zinc-300 transition hover:bg-white/10"
                      aria-label="Contenu précédent"
                    >
                      <.icon name="hero-chevron-left" class="size-4" />
                    </button>
                    <span id="desktop-card-progress" class="text-xs text-zinc-500">
                      {@card_index + 1} sur {@contenus_total}
                    </span>
                    <button
                      type="button"
                      id="card-next"
                      phx-click="card_next"
                      class="flex size-9 items-center justify-center rounded-full border border-white/10 bg-white/5 text-zinc-300 transition hover:bg-white/10"
                      aria-label="Contenu suivant"
                    >
                      <.icon name="hero-chevron-right" class="size-4" />
                    </button>
                  </div>

                  <div :if={@contenus == []} class="mt-16 text-center text-sm text-zinc-500">
                    Aucun contenu pour l'instant.
                  </div>

                  <%= if (c = current_contenu(@contenus, @card_index)) do %>
                    <.contenu_card
                      c={c}
                      playing={@contenu_playing}
                      tabs={@contenu_tabs}
                      fig_pending={@contenu_fig_pending}
                      search_states={@search_states}
                      provenances={@provenances}
                      desktop={true}
                    />
                  <% end %>
                </div>
              <% else %>
                <div id="contenus" class="mx-auto flex w-full max-w-[68rem] flex-col gap-4 pb-8">
                  <div :if={@contenus == []} class="mt-16 text-center text-sm text-zinc-500">
                    Aucun contenu pour l'instant.
                  </div>

                  <.contenu_card
                    :for={c <- @contenus}
                    c={c}
                    playing={@contenu_playing}
                    tabs={@contenu_tabs}
                    fig_pending={@contenu_fig_pending}
                    search_states={@search_states}
                    provenances={@provenances}
                  />

                  <div
                    :if={@contenus != [] and length(@contenus) < @contenus_total}
                    id="contenus-more"
                    phx-hook="LoadMore"
                    aria-hidden="true"
                    class="flex h-10 items-center justify-center"
                  >
                    <span class="size-1.5 animate-pulse rounded-full bg-zinc-600"></span>
                  </div>
                </div>
              <% end %>
          <% end %>
        </main>
      </div>

      <%!-- Menu du + (bottom sheet) --%>
      <%= if @menu_open do %>
        <div
          id="menu"
          class="fixed inset-0 z-40 flex items-end justify-center bg-black/60 backdrop-blur-sm"
        >
          <div
            class="w-full max-w-md rounded-t-3xl border-t border-white/10 bg-zinc-900 p-3 pb-8 shadow-2xl"
            phx-click-away="menu"
          >
            <div class="mx-auto mb-3 h-1 w-10 rounded-full bg-white/15"></div>

            <button
              id="menu-apprendre"
              phx-click="open_modal"
              phx-value-kind="apprendre"
              class="flex w-full items-center gap-3 rounded-2xl px-3 py-3 text-left transition hover:bg-white/5"
            >
              <span class="flex size-10 items-center justify-center rounded-xl bg-emerald-400/15 text-emerald-300">
                <.icon name="hero-academic-cap" class="size-5" />
              </span>
              <span>
                <span class="block text-sm font-medium text-zinc-100">Je veux apprendre un truc</span>
                <span class="block text-xs text-zinc-500">PDF, liens + prompt → des fiches</span>
              </span>
            </button>

            <button
              id="menu-flux"
              phx-click="open_modal"
              phx-value-kind="flux"
              class="flex w-full items-center gap-3 rounded-2xl px-3 py-3 text-left transition hover:bg-white/5"
            >
              <span class="flex size-10 items-center justify-center rounded-xl bg-sky-400/15 text-sky-300">
                <.icon name="hero-rss" class="size-5" />
              </span>
              <span>
                <span class="block text-sm font-medium text-zinc-100">Suivre un flux</span>
                <span class="block text-xs text-zinc-500">YouTube ou RSS → une pastille d'articles</span>
              </span>
            </button>

            <button
              id="menu-creer"
              phx-click="open_modal"
              phx-value-kind="creer"
              class="flex w-full items-center gap-3 rounded-2xl px-3 py-3 text-left transition hover:bg-white/5"
            >
              <span class="flex size-10 items-center justify-center rounded-xl bg-violet-400/15 text-violet-300">
                <.icon name="hero-document-text" class="size-5" />
              </span>
              <span>
                <span class="block text-sm font-medium text-zinc-100">Créer un contenu</span>
                <span class="block text-xs text-zinc-500">PDF, liens + prompt → un contenu rédigé</span>
              </span>
            </button>

            <button
              id="menu-fermer"
              phx-click="menu"
              class="mt-2 w-full rounded-2xl py-2.5 text-sm text-zinc-500 transition hover:text-zinc-300"
            >
              Fermer
            </button>
          </div>
        </div>
      <% end %>

      <%!-- Modal : créer un contenu --%>
      <%= if @modal == :creer do %>
        <div
          id="modal-creer"
          class="fixed inset-0 z-50 flex items-end justify-center bg-black/70 p-2 backdrop-blur-sm sm:items-center"
        >
          <div
            phx-click-away="close_modal"
            class="w-full max-w-md rounded-3xl border border-white/10 bg-zinc-900 p-5 shadow-2xl"
          >
            <div class="mb-4 flex items-center justify-between">
              <h2 class="text-base font-semibold text-zinc-100">Créer un contenu</h2>
              <button
                id="creer-x"
                phx-click="close_modal"
                class="rounded-full p-1.5 text-zinc-500 transition hover:bg-white/10 hover:text-zinc-200"
              >
                <.icon name="hero-x-mark" class="size-5" />
              </button>
            </div>

            <.form for={@form_creer} id="creer-form" phx-change="validate" phx-submit="submit_creer">
              <.input
                field={@form_creer[:name]}
                type="text"
                label="Nom de la pastille"
                required
                class={@input_class}
              />
              <.input
                field={@form_creer[:prompt]}
                type="textarea"
                label="Prompt (règles du contenu)"
                class={@input_class}
              />
              <.matiere
                kind="creer"
                matiere={@matiere_creer}
                file_class={@file_class}
                upload={@uploads.files}
              />
              <div class="flex justify-end gap-2">
                <button
                  type="button"
                  id="creer-cancel"
                  phx-click="close_modal"
                  class="rounded-xl px-4 py-2 text-sm text-zinc-400 transition hover:text-zinc-200"
                >
                  Annuler
                </button>
                <button
                  type="submit"
                  id="creer-submit"
                  class="rounded-xl bg-emerald-400 px-4 py-2 text-sm font-semibold text-zinc-950 transition hover:bg-emerald-300"
                >
                  Envoyer
                </button>
              </div>
            </.form>
          </div>
        </div>
      <% end %>

      <%!-- Modal : apprendre un truc --%>
      <%= if @modal == :apprendre do %>
        <div
          id="modal-apprendre"
          class="fixed inset-0 z-50 flex items-end justify-center bg-black/70 p-2 backdrop-blur-sm sm:items-center"
        >
          <div
            phx-click-away="close_modal"
            class="w-full max-w-md rounded-3xl border border-white/10 bg-zinc-900 p-5 shadow-2xl"
          >
            <div class="mb-4 flex items-center justify-between">
              <h2 class="text-base font-semibold text-zinc-100">Je veux apprendre un truc</h2>
              <button
                id="apprendre-x"
                phx-click="close_modal"
                class="rounded-full p-1.5 text-zinc-500 transition hover:bg-white/10 hover:text-zinc-200"
              >
                <.icon name="hero-x-mark" class="size-5" />
              </button>
            </div>

            <.form
              for={@form_apprendre}
              id="apprendre-form"
              phx-change="validate"
              phx-submit="submit_apprendre"
            >
              <.input
                field={@form_apprendre[:name]}
                type="text"
                label="Nom de la pastille"
                required
                class={@input_class}
              />
              <.input
                field={@form_apprendre[:prompt]}
                type="textarea"
                label="Prompt"
                class={@input_class}
              />
              <.matiere
                kind="apprendre"
                matiere={@matiere_apprendre}
                file_class={@file_class}
                upload={@uploads.files}
              />
              <div class="flex justify-end gap-2">
                <button
                  type="button"
                  id="apprendre-cancel"
                  phx-click="close_modal"
                  class="rounded-xl px-4 py-2 text-sm text-zinc-400 transition hover:text-zinc-200"
                >
                  Annuler
                </button>
                <button
                  type="submit"
                  id="apprendre-submit"
                  class="rounded-xl bg-emerald-400 px-4 py-2 text-sm font-semibold text-zinc-950 transition hover:bg-emerald-300"
                >
                  Envoyer
                </button>
              </div>
            </.form>
          </div>
        </div>
      <% end %>

      <%!-- Modal : suivre un flux RSS --%>
      <%= if @modal == :flux do %>
        <div
          id="modal-flux"
          class="fixed inset-0 z-50 flex items-end justify-center bg-black/70 p-2 backdrop-blur-sm sm:items-center"
        >
          <div
            phx-click-away="close_modal"
            class="w-full max-w-md rounded-3xl border border-white/10 bg-zinc-900 p-5 shadow-2xl"
          >
            <div class="mb-4 flex items-center justify-between">
              <h2 class="text-base font-semibold text-zinc-100">Suivre un flux</h2>
              <button
                id="flux-x"
                phx-click="close_modal"
                class="rounded-full p-1.5 text-zinc-500 transition hover:bg-white/10 hover:text-zinc-200"
              >
                <.icon name="hero-x-mark" class="size-5" />
              </button>
            </div>

            <.form for={@form_flux} id="flux-form" phx-submit="submit_flux">
              <input type="hidden" name="flux[mode]" value={@flux_mode} />

              <div class="mb-4 flex rounded-full bg-white/5 p-1 text-xs font-medium">
                <button
                  type="button"
                  id="flux-mode-youtube"
                  phx-click="flux_mode"
                  phx-value-mode="youtube"
                  class={[
                    "flex-1 rounded-full px-3 py-1.5 transition",
                    if(@flux_mode == "youtube",
                      do: "bg-white/10 text-zinc-100",
                      else: "text-zinc-500 hover:text-zinc-300"
                    )
                  ]}
                >
                  YouTube
                </button>
                <button
                  type="button"
                  id="flux-mode-autre"
                  phx-click="flux_mode"
                  phx-value-mode="autre"
                  class={[
                    "flex-1 rounded-full px-3 py-1.5 transition",
                    if(@flux_mode == "autre",
                      do: "bg-white/10 text-zinc-100",
                      else: "text-zinc-500 hover:text-zinc-300"
                    )
                  ]}
                >
                  Autre flux
                </button>
              </div>

              <%= if @flux_mode == "youtube" do %>
                <.input
                  field={@form_flux[:youtube_id]}
                  type="text"
                  label="ID de la chaîne YouTube"
                  placeholder="UC…"
                  required
                  class={@input_class}
                />
                <p class="mt-1.5 text-[11px] leading-relaxed text-zinc-500">
                  Ouvre la page de la chaîne sur YouTube, clique sur « … » dans la description,
                  descends tout en bas, clique sur « Partager la chaîne » et copie l'ID (UC…).
                </p>
              <% else %>
                <.input
                  field={@form_flux[:url]}
                  type="url"
                  label="URL du flux RSS / Atom"
                  placeholder="https://…"
                  required
                  class={@input_class}
                />
              <% end %>

              <div class="mt-3 flex justify-end gap-2">
                <button
                  type="button"
                  id="flux-cancel"
                  phx-click="close_modal"
                  class="rounded-xl px-4 py-2 text-sm text-zinc-400 transition hover:text-zinc-200"
                >
                  Annuler
                </button>
                <button
                  type="submit"
                  id="flux-submit"
                  class="rounded-xl bg-emerald-400 px-4 py-2 text-sm font-semibold text-zinc-950 transition hover:bg-emerald-300"
                >
                  Envoyer
                </button>
              </div>
            </.form>
          </div>
        </div>
      <% end %>

      <%!-- Modal : supprimer une pastille --%>
      <%= if @modal == :supprimer do %>
        <div
          id="modal-supprimer"
          class="fixed inset-0 z-50 flex items-end justify-center bg-black/70 p-2 backdrop-blur-sm sm:items-center"
        >
          <div
            phx-click-away="close_modal"
            class="w-full max-w-md rounded-3xl border border-white/10 bg-zinc-900 p-5 shadow-2xl"
          >
            <h2 class="text-base font-semibold text-zinc-100">Supprimer cette pastille ?</h2>
            <p class="mt-2 text-sm leading-relaxed text-zinc-400">
              <span :if={@selected} class="font-medium text-zinc-200">{@selected.name}</span>
              et tous ses contenus seront retirés de ton écran. Cette action est définitive.
            </p>
            <div class="mt-5 flex justify-end gap-2">
              <button
                type="button"
                id="delete-cancel"
                phx-click="close_modal"
                class="rounded-xl px-4 py-2 text-sm text-zinc-400 transition hover:text-zinc-200"
              >
                Annuler
              </button>
              <button
                type="button"
                id="delete-confirm"
                phx-click="confirm_delete"
                class="rounded-xl bg-rose-500 px-4 py-2 text-sm font-semibold text-white transition hover:bg-rose-400"
              >
                Supprimer
              </button>
            </div>
          </div>
        </div>
      <% end %>

      <%!-- Modal : apprendre ça --%>
      <%= if @modal == :ca do %>
        <div
          id="modal-ca"
          class="fixed inset-0 z-50 flex items-end justify-center bg-black/70 p-2 backdrop-blur-sm sm:items-center"
        >
          <div
            phx-click-away="close_modal"
            class="w-full max-w-md rounded-3xl border border-white/10 bg-zinc-900 p-5 shadow-2xl"
          >
            <div class="mb-4 flex items-start justify-between gap-3">
              <div>
                <h2 class="text-base font-semibold text-zinc-100">Apprendre ça</h2>
                <p class="mt-0.5 line-clamp-1 text-xs text-zinc-500">{@cible && @cible.title}</p>
              </div>
              <button
                id="ca-x"
                phx-click="close_modal"
                class="rounded-full p-1.5 text-zinc-500 transition hover:bg-white/10 hover:text-zinc-200"
              >
                <.icon name="hero-x-mark" class="size-5" />
              </button>
            </div>

            <.form for={@form_ca} id="ca-form" phx-submit="submit_ca">
              <.input
                field={@form_ca[:name]}
                type="text"
                label="Nom de la nouvelle pastille"
                required
                class={@input_class}
              />
              <.input
                field={@form_ca[:prompt]}
                type="textarea"
                label="Prompt (optionnel : sinon on part du titre de l'article)"
                class={@input_class}
              />
              <div class="flex justify-end gap-2">
                <button
                  type="button"
                  id="ca-cancel"
                  phx-click="close_modal"
                  class="rounded-xl px-4 py-2 text-sm text-zinc-400 transition hover:text-zinc-200"
                >
                  Annuler
                </button>
                <button
                  type="submit"
                  id="ca-submit"
                  class="rounded-xl bg-emerald-400 px-4 py-2 text-sm font-semibold text-zinc-950 transition hover:bg-emerald-300"
                >
                  Envoyer
                </button>
              </div>
            </.form>
          </div>
        </div>
      <% end %>

      <%!-- Modal : contenu ciblé (réponse de recherche) --%>
      <%= if @focus_contenu do %>
        <div
          id="modal-contenu-focus"
          class="fixed inset-0 z-50 flex items-end justify-center bg-black/70 p-2 backdrop-blur-sm sm:items-center"
        >
          <div
            phx-click-away="close_contenu_focus"
            class="max-h-[85vh] w-full max-w-lg overflow-y-auto rounded-3xl border border-white/10 bg-zinc-900 p-5 shadow-2xl"
          >
            <div class="mb-3 flex items-start justify-between gap-3">
              <h2 class="text-base font-semibold text-zinc-100">{@focus_contenu.title}</h2>
              <button
                id="contenu-focus-x"
                phx-click="close_contenu_focus"
                class="rounded-full p-1.5 text-zinc-500 transition hover:bg-white/10 hover:text-zinc-200"
              >
                <.icon name="hero-x-mark" class="size-5" />
              </button>
            </div>

            <div
              :if={@focus_contenu.body in [nil, ""]}
              id={"need-focus-#{@focus_contenu.id}"}
              phx-hook="Need"
              data-id={@focus_contenu.id}
              data-kind="contenu"
              data-immediate="true"
              class="flex items-center gap-2 text-xs text-zinc-500"
            >
              <span class="size-3 animate-spin rounded-full border-2 border-zinc-600 border-t-emerald-300"></span>
              Génération en cours…
            </div>

            <div
              id="contenu-focus-body"
              class="text-sm leading-relaxed whitespace-pre-line text-zinc-300"
            >
              {@focus_contenu.body}
            </div>

            <div class="mt-4 flex flex-wrap items-center gap-2">
              <a
                :if={@focus_contenu.source_url}
                href={@focus_contenu.source_url}
                target="_blank"
                rel="noopener noreferrer"
                class="rounded-full bg-white/5 px-3 py-1.5 text-xs text-zinc-300 transition hover:bg-white/10"
              >
                source ↗
              </a>
              <%= if prov = Map.get(@provenances, @focus_contenu.id) do %>
                <button
                  type="button"
                  id="contenu-focus-provenance"
                  phx-click="open_contenu"
                  phx-value-id={prov.id}
                  class="max-w-full truncate rounded-full bg-white/5 px-3 py-1.5 text-xs text-zinc-300 transition hover:bg-white/10"
                >
                  Provenance : {prov.title}
                </button>
              <% end %>
            </div>
          </div>
        </div>
      <% end %>

      <%!-- Modal : ajouter une fiche à la main --%>
      <%= if @modal == :nouvelle_fiche do %>
        <div
          id="modal-fiche-manuelle"
          class="fixed inset-0 z-50 flex items-end justify-center bg-black/70 p-2 backdrop-blur-sm sm:items-center"
        >
          <div
            phx-click-away="close_modal"
            class="w-full max-w-md rounded-3xl border border-white/10 bg-zinc-900 p-5 shadow-2xl"
          >
            <div class="mb-4 flex items-start justify-between gap-3">
              <div>
                <h2 class="text-base font-semibold text-zinc-100">Ajouter une fiche</h2>
                <p class="mt-0.5 text-xs text-zinc-500">Écris la question et sa réponse.</p>
              </div>
              <button
                id="fiche-manuelle-x"
                phx-click="close_modal"
                class="rounded-full p-1.5 text-zinc-500 transition hover:bg-white/10 hover:text-zinc-200"
              >
                <.icon name="hero-x-mark" class="size-5" />
              </button>
            </div>

            <.form
              for={@form_fiche_manuelle}
              id="fiche-manuelle-form"
              phx-submit="submit_new_fiche"
            >
              <.input
                field={@form_fiche_manuelle[:question]}
                type="textarea"
                label="Question"
                required
                placeholder="Ex. : que veut dire 'to put off' ?"
                class={@input_class}
              />
              <.input
                field={@form_fiche_manuelle[:reponse]}
                type="textarea"
                label="Réponse"
                required
                placeholder="Ex. : remettre à plus tard"
                class={@input_class}
              />
              <div class="flex justify-end gap-2">
                <button
                  type="button"
                  id="fiche-manuelle-cancel"
                  phx-click="close_modal"
                  class="rounded-xl px-4 py-2 text-sm text-zinc-400 transition hover:text-zinc-200"
                >
                  Annuler
                </button>
                <button
                  type="submit"
                  id="fiche-manuelle-submit"
                  class="rounded-xl bg-emerald-400 px-4 py-2 text-sm font-semibold text-zinc-950 transition hover:bg-emerald-300"
                >
                  Ajouter
                </button>
              </div>
            </.form>
          </div>
        </div>
      <% end %>

      <%!-- Modal : chercher sur internet depuis un contenu --%>
      <%= if @modal == :recherche do %>
        <div
          id="modal-recherche"
          class="fixed inset-0 z-50 flex items-end justify-center bg-black/70 p-2 backdrop-blur-sm sm:items-center"
        >
          <div
            phx-click-away="close_modal"
            class="w-full max-w-md rounded-3xl border border-white/10 bg-zinc-900 p-5 shadow-2xl"
          >
            <div class="mb-4 flex items-start justify-between gap-3">
              <div>
                <h2 class="text-base font-semibold text-zinc-100">Chercher sur internet</h2>
                <p class="mt-0.5 line-clamp-1 text-xs text-zinc-500">{@cible && @cible.title}</p>
              </div>
              <button
                id="recherche-x"
                phx-click="close_modal"
                class="rounded-full p-1.5 text-zinc-500 transition hover:bg-white/10 hover:text-zinc-200"
              >
                <.icon name="hero-x-mark" class="size-5" />
              </button>
            </div>

            <.form for={@form_recherche} id="recherche-form" phx-submit="submit_recherche">
              <.input
                field={@form_recherche[:prompt]}
                type="textarea"
                label="Prompt (la recherche utilisera ce prompt, le titre et le contenu de cet article)"
                required
                placeholder="Ex. : cherche des exemples concrets et les critiques"
                class={@input_class}
              />
              <p class="mb-3 text-[11px] leading-snug text-zinc-500">
                Le résultat est ajouté comme un seul nouveau contenu dans cette pastille.
              </p>
              <div class="flex justify-end gap-2">
                <button
                  type="button"
                  id="recherche-cancel"
                  phx-click="close_modal"
                  class="rounded-xl px-4 py-2 text-sm text-zinc-400 transition hover:text-zinc-200"
                >
                  Annuler
                </button>
                <button
                  type="submit"
                  id="recherche-submit"
                  class="rounded-xl bg-emerald-400 px-4 py-2 text-sm font-semibold text-zinc-950 transition hover:bg-emerald-300"
                >
                  Envoyer
                </button>
              </div>
            </.form>
          </div>
        </div>
      <% end %>

      <%!-- Modal : réglages de la pastille --%>
      <%= if @modal == :settings and @settings do %>
        <div
          id="modal-settings"
          class="fixed inset-0 z-50 flex items-end justify-center bg-black/70 p-2 backdrop-blur-sm sm:items-center"
        >
          <div
            phx-click-away="close_modal"
            class="w-full max-w-md rounded-3xl border border-white/10 bg-zinc-900 p-5 shadow-2xl"
          >
            <div class="mb-4 flex items-center justify-between">
              <h2 class="text-base font-semibold text-zinc-100">Réglages</h2>
              <button
                id="settings-x"
                phx-click="close_modal"
                class="rounded-full p-1.5 text-zinc-500 transition hover:bg-white/10 hover:text-zinc-200"
              >
                <.icon name="hero-x-mark" class="size-5" />
              </button>
            </div>

            <dl class="space-y-3 text-sm">
              <div :if={@selected && @selected.kind != "flux"}>
                <dt class="text-[11px] tracking-widest text-zinc-500 uppercase">Avatar</dt>
                <dd class="mt-1.5 flex items-center gap-3">
                  <span class="flex size-12 shrink-0 items-center justify-center overflow-hidden rounded-full border border-white/10 bg-white/5">
                    <img
                      :if={@selected.avatar_url}
                      src={@selected.avatar_url}
                      alt=""
                      class="size-full object-cover"
                    />
                    <span
                      :if={is_nil(@selected.avatar_url)}
                      class="text-sm font-semibold text-zinc-300"
                    >
                      {initial(@selected.name)}
                    </span>
                  </span>
                  <button
                    type="button"
                    id="random-avatar"
                    phx-click="random_avatar"
                    class="rounded-full bg-white/5 px-3 py-1.5 text-xs font-medium text-zinc-200 transition hover:bg-white/10"
                  >
                    Aléatoire
                  </button>
                </dd>
              </div>
              <div>
                <dt class="text-[11px] tracking-widest text-zinc-500 uppercase">Nom</dt>
                <dd class="mt-0.5 text-zinc-200">{@settings.name}</dd>
              </div>
              <div>
                <dt class="text-[11px] tracking-widest text-zinc-500 uppercase">Type</dt>
                <dd class="mt-0.5 text-zinc-200">{@settings.kind} · {@settings.status}</dd>
              </div>
              <div>
                <dt class="text-[11px] tracking-widest text-zinc-500 uppercase">Source</dt>
                <dd class="mt-0.5 break-all text-zinc-200">{@settings.source}</dd>
              </div>
              <div>
                <dt class="text-[11px] tracking-widest text-zinc-500 uppercase">Prompt</dt>
                <dd class="mt-0.5 whitespace-pre-line text-zinc-200">
                  {@settings.prompt}
                </dd>
              </div>
              <div :if={@settings.sources != []}>
                <dt class="text-[11px] tracking-widest text-zinc-500 uppercase">Sources web</dt>
                <dd class="mt-0.5">
                  <ul id="settings-sources" class="space-y-1">
                    <li :for={s <- @settings.sources} class="truncate text-xs">
                      <a
                        href={s["url"]}
                        target="_blank"
                        rel="noopener noreferrer"
                        class="text-emerald-300 underline decoration-emerald-400/30 underline-offset-2 transition hover:text-emerald-200"
                      >
                        {s["title"] || s["url"]}
                      </a>
                    </li>
                  </ul>
                </dd>
              </div>
            </dl>
          </div>
        </div>
      <% end %>

      <%!-- Modal : toutes les fiches / tous les contenus de la pastille --%>
      <%= if @modal == :items and @items_list do %>
        <div
          id="modal-items"
          class="fixed inset-0 z-50 flex items-end justify-center bg-black/70 p-2 backdrop-blur-sm sm:items-center"
        >
          <div
            phx-click-away="close_modal"
            class="w-full max-w-md rounded-3xl border border-white/10 bg-zinc-900 p-5 shadow-2xl"
          >
            <div class="mb-4 flex items-center justify-between">
              <h2 class="text-base font-semibold text-zinc-100">
                {@items_list.title} ({length(@items_list.rows)})
              </h2>
              <button
                id="items-x"
                phx-click="close_modal"
                class="rounded-full p-1.5 text-zinc-500 transition hover:bg-white/10 hover:text-zinc-200"
              >
                <.icon name="hero-x-mark" class="size-5" />
              </button>
            </div>

            <p :if={@items_list.rows == []} class="text-sm text-zinc-500">
              {@items_list.empty}
            </p>

            <ul id="items-list" class="max-h-80 space-y-1 overflow-y-auto">
              <li
                :for={item <- @items_list.rows}
                id={"item-row-#{item.kind}-#{item.id}"}
                class="flex items-start justify-between gap-2 rounded-lg px-2 py-1.5 text-sm text-zinc-300 hover:bg-white/5"
              >
                <div class="min-w-0 flex-1">
                  <p class="break-words">
                    {item.title}
                    <a
                      :if={item.source_url}
                      href={item.source_url}
                      target="_blank"
                      rel="noopener noreferrer"
                      class="ml-1 text-[11px] text-emerald-300/80 underline decoration-emerald-400/20 underline-offset-2"
                    >
                      source
                    </a>
                  </p>
                  <p
                    :if={item.sub not in [nil, ""]}
                    class="mt-0.5 line-clamp-2 text-xs text-zinc-500"
                  >
                    {item.sub}
                  </p>
                </div>
                <button
                  type="button"
                  id={"supprimer-item-#{item.kind}-#{item.id}"}
                  phx-click="delete_item"
                  phx-value-kind={item.kind}
                  phx-value-id={item.id}
                  class="shrink-0 rounded-md p-1 text-zinc-500 transition hover:bg-white/10 hover:text-rose-300"
                  aria-label="Supprimer"
                >
                  <.icon name="hero-x-mark" class="size-4" />
                </button>
              </li>
            </ul>
          </div>
        </div>
      <% end %>

      <%!-- Modal : ajouter des questions à la pastille --%>
      <%= if @modal == :more do %>
        <div
          id="modal-more"
          class="fixed inset-0 z-50 flex items-end justify-center bg-black/70 p-2 backdrop-blur-sm sm:items-center"
        >
          <div
            phx-click-away="close_modal"
            class="w-full max-w-md rounded-3xl border border-white/10 bg-zinc-900 p-5 shadow-2xl"
          >
            <div class="mb-4 flex items-center justify-between">
              <h2 class="text-base font-semibold text-zinc-100">
                {if @selected && @selected.kind == "contenu",
                  do: "Ajouter du contenu",
                  else: "Ajouter des questions"}
              </h2>
              <button
                id="more-x"
                phx-click="close_modal"
                class="rounded-full p-1.5 text-zinc-500 transition hover:bg-white/10 hover:text-zinc-200"
              >
                <.icon name="hero-x-mark" class="size-5" />
              </button>
            </div>

            <.form for={@form_more} id="more-form" phx-submit="submit_more">
              <.input
                field={@form_more[:prompt]}
                type="textarea"
                label={
                  if @selected && @selected.kind == "contenu",
                    do: "Dis ce que tu veux ajouter",
                    else: "Dis ce que tu veux apprendre en plus"
                }
                placeholder="Ex. : tiens, rajoute des questions sur la gestion du risque"
                class={@input_class}
              />

              <div
                :if={@more_has_docs}
                class="mb-3 rounded-2xl border border-white/10 bg-white/[0.03] p-3"
              >
                <.input
                  field={@form_more[:web]}
                  type="checkbox"
                  label="Chercher sur le web"
                  class="size-4 accent-emerald-400"
                />
                <p class="text-[11px] leading-relaxed text-zinc-500">
                  Coché : va chercher des informations sur le web pour ce sujet (plus lent, ajoute des sources).
                </p>
              </div>
              <div class="flex justify-end gap-2">
                <button
                  type="button"
                  id="more-cancel"
                  phx-click="close_modal"
                  class="rounded-xl px-4 py-2 text-sm text-zinc-400 transition hover:text-zinc-200"
                >
                  Annuler
                </button>
                <button
                  type="submit"
                  id="more-submit"
                  class="rounded-xl bg-emerald-400 px-4 py-2 text-sm font-semibold text-zinc-950 transition hover:bg-emerald-300"
                >
                  Ajouter
                </button>
              </div>
            </.form>
          </div>
        </div>
      <% end %>
    </Layouts.app>
    """
  end
end
