defmodule ScrollcardsWeb.Layouts do
  @moduledoc """
  This module holds layouts and related functionality
  used by your application.
  """
  use ScrollcardsWeb, :html

  # Embed all files in layouts/* within this module.
  # The default root.html.heex file contains the HTML
  # skeleton of your application, namely HTML headers
  # and other static content.
  embed_templates "layouts/*"

  # Avatar du compte : identicon enregistré, sinon dérivé de l'email.
  def user_avatar(%{avatar_url: url}) when is_binary(url) and url != "", do: url
  def user_avatar(%{email: email}) when is_binary(email), do: Scrollcards.Avatar.identicon(email)
  def user_avatar(_), do: nil

  @doc """
    Renders your app layout.

  This function is typically invoked from every template,
  and it often contains your application menu, sidebar,
  or similar.

  ## Examples

      <Layouts.app flash={@flash}>
        <h1>Content</h1>
      </Layouts.app>

  """
  attr :flash, :map, required: true, doc: "the map of flash messages"

  attr :current_scope, :map,
    default: nil,
    doc: "the current [scope](https://phoenix.hexdocs.pm/scopes.html)"

  attr :user_menu_open, :boolean, default: false, doc: "whether the account menu is open"

  attr :hide_header, :boolean,
    default: false,
    doc: "hide the top header (desktop shell renders its own sidebar)"

  slot :inner_block, required: true

  def app(assigns) do
    ~H"""
    <div class="min-h-dvh bg-zinc-950 text-zinc-100 antialiased">
      <header
        :if={not @hide_header}
        class="mx-auto flex w-full max-w-md items-center justify-between px-5 pt-5 pb-2 lg:max-w-none lg:px-6 lg:pt-6"
      >
        <a href="/" class="flex items-center gap-2 text-sm font-semibold tracking-tight text-zinc-200">
          <span class="inline-block size-2 rounded-full bg-emerald-400"></span> scrollcards
        </a>
        <div class="relative flex items-center gap-3 text-xs text-zinc-500">
          <.user_menu current_scope={@current_scope} user_menu_open={@user_menu_open} />
        </div>
      </header>

      <main class="mx-auto w-full max-w-md px-3 pt-2 pb-24 lg:max-w-none lg:px-6 lg:pt-4">
        {render_slot(@inner_block)}
      </main>

      <.flash_group flash={@flash} />
    </div>
    """
  end

  attr :current_scope, :map, default: nil
  attr :user_menu_open, :boolean, default: false
  attr :menu_align, :string, default: "right"

  def user_menu(assigns) do
    ~H"""
    <%= if @current_scope do %>
      <button
        type="button"
        id="user-menu-btn"
        phx-click="toggle_user_menu"
        aria-label="Menu du compte"
        class="flex items-center justify-center overflow-hidden rounded-full bg-white/5 ring-1 ring-white/10 transition hover:ring-2 hover:ring-emerald-400/30"
        style="width: 46px; height: 46px; min-width: 46px; min-height: 46px; max-width: 46px; max-height: 46px; flex: 0 0 auto; padding: 0; border: 0; line-height: 0;"
      >
        <img
          src={user_avatar(@current_scope)}
          alt=""
          class="object-cover"
          style="display: block; width: 46px; height: 46px; min-width: 46px; min-height: 46px; object-fit: cover;"
        />
      </button>

      <div
        :if={@user_menu_open}
        id="user-menu"
        phx-click-away="close_user_menu"
        class={[
          "absolute top-11 z-40 w-64 rounded-2xl border border-white/10 bg-zinc-900 p-3 shadow-2xl",
          if(@menu_align == "left", do: "left-0", else: "right-0")
        ]}
      >
        <div class="flex items-center gap-3">
          <span
            class="flex shrink-0 items-center justify-center overflow-hidden rounded-full border border-white/10 bg-white/5"
            style="width: 48px; height: 48px; min-width: 48px; min-height: 48px; padding: 0; line-height: 0;"
          >
            <img
              src={user_avatar(@current_scope)}
              alt=""
              class="object-cover"
              style="display: block; width: 100%; height: 100%; object-fit: cover;"
            />
          </span>
          <div class="min-w-0">
            <p class="truncate text-xs font-medium text-zinc-200">{@current_scope.email}</p>
            <button
              type="button"
              id="user-avatar-random"
              phx-click="random_user_avatar"
              class="mt-1.5 rounded-full bg-white/5 px-2.5 py-1 text-[11px] font-medium text-zinc-300 transition hover:bg-white/10"
            >
              Aléatoire
            </button>
          </div>
        </div>

        <form action="/logout" method="post" class="mt-3 border-t border-white/10 pt-3">
          <input
            type="hidden"
            name="_csrf_token"
            value={Plug.CSRFProtection.get_csrf_token()}
          />
          <button
            type="submit"
            id="user-logout"
            class="w-full rounded-xl px-3 py-2 text-left text-xs text-zinc-400 transition hover:bg-white/5 hover:text-zinc-200"
          >
            Déconnexion
          </button>
        </form>
      </div>
    <% end %>
    """
  end

  @doc """
  Shows the flash group with standard titles and content.

  ## Examples

      <.flash_group flash={@flash} />
  """
  attr :flash, :map, required: true, doc: "the map of flash messages"
  attr :id, :string, default: "flash-group", doc: "the optional id of flash container"

  def flash_group(assigns) do
    ~H"""
    <div id={@id} aria-live="polite">
      <.flash kind={:info} flash={@flash} />
      <.flash kind={:error} flash={@flash} />

      <.flash
        id="client-error"
        kind={:error}
        title={gettext("We can't find the internet")}
        phx-disconnected={
          show(".phx-client-error #client-error")
          |> JS.remove_attribute("hidden", to: ".phx-client-error #client-error")
        }
        phx-connected={hide("#client-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>

      <.flash
        id="server-error"
        kind={:error}
        title={gettext("Something went wrong!")}
        phx-disconnected={
          show(".phx-server-error #server-error")
          |> JS.remove_attribute("hidden", to: ".phx-server-error #server-error")
        }
        phx-connected={hide("#server-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>
    </div>
    """
  end

  @doc """
  Provides dark vs light theme toggle based on themes defined in app.css.

  See <head> in root.html.heex which applies the theme before page load.
  """
  def theme_toggle(assigns) do
    ~H"""
    <div class="card relative flex flex-row items-center border-2 border-base-300 bg-base-300 rounded-full">
      <div class="absolute w-1/3 h-full rounded-full border-1 border-base-200 bg-base-100 brightness-200 left-0 [[data-theme=light]_&]:left-1/3 [[data-theme=dark]_&]:left-2/3 [[data-theme-source=system]_&]:!left-0 transition-[left]" />

      <button
        class="flex p-2 cursor-pointer w-1/3"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="system"
      >
        <.icon name="hero-computer-desktop-micro" class="size-4 opacity-75 hover:opacity-100" />
      </button>

      <button
        class="flex p-2 cursor-pointer w-1/3"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="light"
      >
        <.icon name="hero-sun-micro" class="size-4 opacity-75 hover:opacity-100" />
      </button>

      <button
        class="flex p-2 cursor-pointer w-1/3"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="dark"
      >
        <.icon name="hero-moon-micro" class="size-4 opacity-75 hover:opacity-100" />
      </button>
    </div>
    """
  end
end
