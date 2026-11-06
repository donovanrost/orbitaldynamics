defmodule OrbitalWorkbench.Repo do
  use Ecto.Repo,
    otp_app: :orbital_workbench,
    adapter: Ecto.Adapters.SQLite3
end
