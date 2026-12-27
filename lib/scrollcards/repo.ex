defmodule Scrollcards.Repo do
  use Ecto.Repo,
    otp_app: :scrollcards,
    adapter: Ecto.Adapters.Postgres
end
