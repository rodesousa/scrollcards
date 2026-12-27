defmodule ScrollcardsWeb.LoginLive do
  use ScrollcardsWeb, :live_view

  on_mount {ScrollcardsWeb.UserAuth, :redirect_if_logged_in}

  @input_class "w-full rounded-xl border border-white/10 bg-white/[0.04] px-3 py-2.5 text-sm text-zinc-100 placeholder:text-zinc-600 focus:border-emerald-400/50 focus:outline-none"

  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:input_class, @input_class)
     |> assign(form: to_form(%{"email" => "", "password" => ""}, as: :session))}
  end

  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div class="mt-16 rounded-3xl border border-white/10 bg-white/[0.03] p-6">
        <h1 class="text-xl font-semibold text-zinc-100">Se connecter</h1>
        <p class="mt-1 mb-5 text-xs text-zinc-500">Les comptes sont créés en console.</p>

        <.form for={@form} id="login-form" action={~p"/login"} method="post">
          <.input field={@form[:email]} type="email" label="Email" required class={@input_class} />
          <.input
            field={@form[:password]}
            type="password"
            label="Mot de passe"
            required
            class={@input_class}
          />
          <button
            type="submit"
            class="mt-3 w-full rounded-2xl bg-emerald-400 py-3 text-sm font-semibold text-zinc-950 transition hover:bg-emerald-300"
          >
            Entrer
          </button>
        </.form>
      </div>
    </Layouts.app>
    """
  end
end
