defmodule OrbitalOrbitData.MixProject do
  use Mix.Project

  def project do
    [
      app: :orbital_orbit_data,
      version: "0.1.0",
      workspace: [tags: [:library]],
      elixir: "~> 1.19",
      elixirc_paths: elixirc_paths(Mix.env()),
      aliases: [
        "test.fast": ["test --exclude exhaustive --exclude integration"],
        precommit: ["cmd ../../tools/gate orbital_orbit_data"]
      ],
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  def application do
    [
      extra_applications: [:logger],
      env: [
        model_validation_providers: [Orbital.OrbitData.ValidationRecords],
        artifact_catalogs: [Orbital.OrbitData.ArtifactCatalog]
      ]
    ]
  end

  def cli do
    [preferred_envs: ["test.fast": :test]]
  end

  defp deps do
    [
      {:orbital_artifact, path: "../orbital_artifact"},
      {:orbital_assurance, path: "../orbital_assurance"},
      {:orbital_astro, path: "../orbital_astro"},
      {:orbital_foundation, path: "../orbital_foundation"},
      {:orbital_workspace_tools,
       path: "../../tools/orbital_workspace_tools", only: [:dev, :test], runtime: false}
    ]
  end

  defp elixirc_paths(:test),
    do: [
      "lib",
      "test/support"
    ]

  defp elixirc_paths(_env), do: ["lib"]
end
