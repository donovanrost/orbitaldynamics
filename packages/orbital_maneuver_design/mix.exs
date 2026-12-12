defmodule OrbitalManeuverDesign.MixProject do
  use Mix.Project

  def project do
    [
      app: :orbital_maneuver_design,
      version: "0.1.0",
      elixir: "~> 1.19",
      elixirc_paths: elixirc_paths(Mix.env()),
      aliases: [
        precommit: ["cmd ../../tools/gate orbital_maneuver_design"]
      ],
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  def application do
    [
      extra_applications: [:logger, :crypto],
      env: [artifact_catalogs: [Orbital.ManeuverDesign.ArtifactCatalog]]
    ]
  end

  defp deps do
    [
      {:orbital_propulsion, path: "../orbital_propulsion"},
      {:orbital_astro, path: "../orbital_astro"},
      {:orbital_ccsds, path: "../orbital_ccsds"},
      {:orbital_workspace_tools,
       path: "../../tools/orbital_workspace_tools", only: [:dev, :test], runtime: false}
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_env), do: ["lib"]
end
