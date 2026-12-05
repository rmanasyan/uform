defmodule Uform.Repo do
  use Ecto.Repo,
    otp_app: :uform,
    adapter: Ecto.Adapters.Postgres
end
