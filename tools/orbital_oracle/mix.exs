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
      {:orbital_dynamics, path: "../../packages/orbital_dynamics"},
      {:orbital_mission_reference, path: "../../packages/orbital_mission_reference"}
    ]
  end
end
