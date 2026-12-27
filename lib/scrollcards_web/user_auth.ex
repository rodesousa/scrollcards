defmodule ScrollcardsWeb.UserAuth do
  @moduledoc "Authentification minimaliste par session (pas d'inscription, comptes créés en console)."

  import Plug.Conn
  import Phoenix.Controller

  use ScrollcardsWeb, :verified_routes

  alias Scrollcards.Accounts

  def log_in_user(conn, user) do
    conn
    |> configure_session(renew: true)
    |> clear_session()
    |> put_session(:user_id, user.id)
    |> redirect(to: ~p"/")
  end

  def log_out_user(conn) do
    conn
    |> configure_session(drop: true)
    |> redirect(to: ~p"/login")
  end

  def on_mount(:require_user, _params, session, socket) do
    user = session["user_id"] && Accounts.get_user(session["user_id"])

    if user do
      {:cont, Phoenix.Component.assign(socket, :current_user, user)}
    else
      {:halt, Phoenix.LiveView.redirect(socket, to: ~p"/login")}
    end
  end

  def on_mount(:redirect_if_logged_in, _params, session, socket) do
    user = session["user_id"] && Accounts.get_user(session["user_id"])

    if user do
      {:halt, Phoenix.LiveView.redirect(socket, to: ~p"/")}
    else
      {:cont, socket}
    end
  end
end
