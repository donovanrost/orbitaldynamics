defmodule OrbitalWorkbench.Application do
  # See https://elixir.hexdocs.pm/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children =
      [
        OrbitalWorkbenchWeb.Telemetry,
        OrbitalWorkbench.Repo,
        OrbitalWorkbench.Catalog.Cache,
        {Ecto.Migrator,
         repos: Application.fetch_env!(:orbital_workbench, :ecto_repos), skip: skip_migrations?()},
        {DNSCluster,
         query: Application.get_env(:orbital_workbench, :dns_cluster_query) || :ignore},
        {Phoenix.PubSub, name: OrbitalWorkbench.PubSub},
        {Task.Supervisor, name: OrbitalWorkbench.StudySupervisor},
        if(Application.get_env(:orbital_workbench, :run_queue, true),
          do: OrbitalWorkbench.RunQueue
        ),
        if(Application.get_env(:orbital_workbench, :warm_inspectors, true),
          do: {Task, &OrbitalWorkbench.Catalog.warm_inspectors/0}
        ),
        # Start a worker by calling: OrbitalWorkbench.Worker.start_link(arg)
        # {OrbitalWorkbench.Worker, arg},
        # Start to serve requests, typically the last entry
        OrbitalWorkbenchWeb.Endpoint
      ]
      |> Enum.reject(&is_nil/1)

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: OrbitalWorkbench.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    OrbitalWorkbenchWeb.Endpoint.config_change(changed, removed)
    :ok
  end

  defp skip_migrations?() do
    # By default, sqlite migrations are run when using a release
    System.get_env("RELEASE_NAME") == nil
  end
end
