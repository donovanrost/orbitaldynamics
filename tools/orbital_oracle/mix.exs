defmodule OrbitalOracle.MixProject do
  use Mix.Project

  def project do
    [
      app: :orbital_oracle,
      version: "0.1.0",
      elixir: "~> 1.19",
      start_permanent: false,
      deps: deps()
    ]
  end

  def application, do: [extra_applications: [:logger]]

  # The oracle drives the library only through its public mix tasks and functions.
  defp deps do
    [
      # dev/test-only in orbital_dynamics, so a dependent loads it explicitly (study_benchmark.v1)
      {:orbital_bench, path: "../../packages/orbital_bench"},
      {:orbital_dynamics, path: "../../packages/orbital_dynamics"},
      {:orbital_mission_reference, path: "../../packages/orbital_mission_reference"}
    ]
  end
end
