defmodule Scrollcards.Accounts do
  alias Scrollcards.Repo
  alias Scrollcards.Accounts.User

  def create_user(attrs) do
    %User{}
    |> User.registration_changeset(attrs)
    |> Repo.insert()
  end

  def get_user(id), do: Repo.get(User, id)

  def get_user_by_email(email) when is_binary(email) do
    Repo.get_by(User, email: String.downcase(email))
  end

  def update_user_avatar(%User{} = user, avatar_url) do
    user
    |> User.changeset(%{avatar_url: avatar_url})
    |> Repo.update()
  end

  def authenticate(email, password) when is_binary(email) and is_binary(password) do
    user = get_user_by_email(email)

    cond do
      user && Bcrypt.verify_pass(password, user.hashed_password) ->
        {:ok, user}

      true ->
        # Coût constant même quand l'email n'existe pas
        Bcrypt.no_user_verify()
        :error
    end
  end

  def authenticate(_, _), do: :error
end
