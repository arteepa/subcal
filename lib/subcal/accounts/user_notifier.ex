defmodule Subcal.Accounts.UserNotifier do
  import Swoosh.Email

  alias Subcal.Mailer
  alias Subcal.Accounts.User

  # Delivers the email using the application mailer.
  defp deliver(recipient, subject, body) do
    email =
      new()
      |> to(recipient)
      |> from({"subcal", from_address()})
      |> subject(subject)
      |> text_body(body)

    with {:ok, _metadata} <- Mailer.deliver(email) do
      {:ok, email}
    end
  end

  defp from_address do
    Application.get_env(:subcal, Subcal.Mailer)[:from_address] || "subcal@example.com"
  end

  @doc """
  Deliver instructions to update a user email.
  """
  def deliver_update_email_instructions(user, url) do
    deliver(user.email, "Confirma tu nuevo correo en subcal", """

    ==============================

    Hola, #{user.email}:

    Para confirmar el cambio de correo, abre este link:

    #{url}

    Si no pediste este cambio, ignora este mensaje.

    ==============================
    """)
  end

  @doc """
  Deliver instructions to log in with a magic link.
  """
  def deliver_login_instructions(user, url) do
    case user do
      %User{confirmed_at: nil} -> deliver_confirmation_instructions(user, url)
      _ -> deliver_magic_link_instructions(user, url)
    end
  end

  defp deliver_magic_link_instructions(user, url) do
    deliver(user.email, "Tu link para entrar a subcal", """

    ==============================

    Hola, #{user.email}:

    Entra a tu cuenta con este link:

    #{url}

    Si no lo pediste, ignora este mensaje.

    ==============================
    """)
  end

  defp deliver_confirmation_instructions(user, url) do
    deliver(user.email, "Confirma tu cuenta de subcal", """

    ==============================

    Hola, #{user.email}:

    Confirma tu cuenta con este link:

    #{url}

    Si no creaste una cuenta en subcal, ignora este mensaje.

    ==============================
    """)
  end
end
