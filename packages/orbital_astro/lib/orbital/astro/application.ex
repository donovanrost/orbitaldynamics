defmodule Orbital.Astro.Application do
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    Code.ensure_loaded!(Orbital.Astro.EarthOrientation.Native)
    Code.ensure_loaded!(Orbital.Astro.Environment.Ephemeris.Native)
    Code.ensure_loaded!(Orbital.Astro.Propagators.Numerical.Native)
    Code.ensure_loaded!(Orbital.Astro.ForceModels.AtmosphericDrag.Native)

    children = [
      {Task.Supervisor, name: Orbital.Astro.ScenarioSupervisor}
    ]

    Supervisor.start_link(children, strategy: :one_for_one, name: Orbital.Astro.Supervisor)
  end
end
