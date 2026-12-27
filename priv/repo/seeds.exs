# Seed : juste un user (cf. spec §5).

alias Scrollcards.Accounts

email = "demo@scrollcards.dev"
password = "scrollcards"

case Accounts.get_user_by_email(email) do
  nil ->
    {:ok, _user} = Accounts.create_user(%{email: email, password: password})
    IO.puts("Seed : user créé — #{email} / #{password}")

  _user ->
    IO.puts("Seed : user #{email} existe déjà.")
end
