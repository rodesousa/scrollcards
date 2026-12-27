defmodule ScrollcardsWeb.LoginRateLimit do
  @moduledoc """
  Limite les tentatives de connexion par IP : au plus @max_failures échecs sur
  @window_ms (15 min). Table ETS partagée, créée paresseusement, expirée au fil de l'eau.
  """

  @table :login_attempts
  @max_failures 10
  @window_ms 15 * 60 * 1000

  use GenServer

  def start_link(_opts), do: GenServer.start_link(__MODULE__, :ok, name: __MODULE__)

  @impl true
  def init(:ok) do
    :ets.new(@table, [:set, :public, :named_table, read_concurrency: true])
    {:ok, %{}}
  end

  @doc "true si l'IP a encore droit à une tentative."
  def allowed?(ip) do
    ensure_table()
    now = System.monotonic_time(:millisecond)

    case :ets.lookup(@table, ip) do
      [{^ip, _count, expires}] when expires <= now ->
        :ets.delete(@table, ip)
        true

      [{^ip, count, _expires}] ->
        count < @max_failures

      [] ->
        true
    end
  end

  @doc "Enregistre un échec pour l'IP."
  def fail(ip) do
    ensure_table()
    now = System.monotonic_time(:millisecond)

    case :ets.lookup(@table, ip) do
      [{^ip, count, expires}] when expires > now ->
        :ets.insert(@table, {ip, count + 1, expires})

      _ ->
        :ets.insert(@table, {ip, 1, now + @window_ms})
    end

    :ok
  end

  @doc "Efface le compteur (connexion réussie)."
  def reset(ip) do
    ensure_table()
    :ets.delete(@table, ip)
    :ok
  end

  defp ensure_table, do: :ok
end
