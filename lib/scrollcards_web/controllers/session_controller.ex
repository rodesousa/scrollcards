defmodule ScrollcardsWeb.SessionController do
  use ScrollcardsWeb, :controller

  alias Scrollcards.Accounts
  alias ScrollcardsWeb.{LoginRateLimit, UserAuth}

  def create(conn, %{"session" => %{"email" => email, "password" => password}}) do
    ip = conn.remote_ip |> :inet.ntoa() |> to_string()

    if LoginRateLimit.allowed?(ip) do
      case Accounts.authenticate(email, password) do
        {:ok, user} ->
          LoginRateLimit.reset(ip)
          UserAuth.log_in_user(conn, user)

        :error ->
          LoginRateLimit.fail(ip)

          conn
          |> put_flash(:error, "Email ou mot de passe incorrect.")
          |> redirect(to: ~p"/login")
      end
    else
      conn
      |> put_flash(:error, "Trop de tentatives. Réessaie dans quelques minutes.")
      |> redirect(to: ~p"/login")
    end
  end

  def create(conn, _params) do
    conn
    |> put_flash(:error, "Email ou mot de passe incorrect.")
    |> redirect(to: ~p"/login")
  end

  def delete(conn, _params) do
    UserAuth.log_out_user(conn)
  end
end
