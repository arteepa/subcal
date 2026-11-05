defmodule Subcal.Repo do
  use Ecto.Repo,
    otp_app: :subcal,
    adapter: Ecto.Adapters.Postgres
end
