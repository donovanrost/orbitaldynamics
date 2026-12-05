defmodule OrbitalPlanning.MixProject do
  use Mix.Project

  def project do
    [
      app: :orbital_planning,
      version: "0.1.0",
      workspace: [tags: [:library]],
      elixir: "~> 1.19",
      elixirc_paths: elixirc_paths(Mix.env()),
      aliases: [
        "test.fast": ["test --exclude exhaustive --exclude integration"],
        precommit: [
          "compile --warnings-as-errors",
          "format",
          "orbital.layers",
          "test.fast"
        ]
      ],
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  def application do
    [
      extra_applications: [:logger],
      env: [artifact_catalogs: [OrbitalDynamics.Planning.ArtifactCatalog]]
    ]
  end

  def cli do
    [preferred_envs: ["test.fast": :test, precommit: :test]]
  end

  defp deps do
    [
      {:orbital_artifact, path: "../orbital_artifact"},
      {:orbital_astro, path: "../orbital_astro"},
      {:orbital_events, path: "../orbital_events"},
      {:orbital_foundation, path: "../orbital_foundation"},
      {:orbital_mission_reference, path: "../orbital_mission_reference", only: :test},
      {:orbital_mission_verification, path: "../orbital_mission_verification", only: :test},
      {:orbital_optimization, path: "../orbital_optimization"},
      {:orbital_orbit_data, path: "../orbital_orbit_data"},
      {:orbital_workspace_tools,
       path: "../../tools/orbital_workspace_tools", only: [:dev, :test], runtime: false}
    ]
  end

  # Tests may use the fixtures orbital_mission_reference's tests share.
  defp elixirc_paths(:test),
    do: ["lib", Path.expand("../orbital_mission_reference/test/support", __DIR__)]

  defp elixirc_paths(_env), do: ["lib"]
end
