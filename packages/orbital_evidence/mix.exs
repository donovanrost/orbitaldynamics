defmodule OrbitalEvidence.MixProject do
  use Mix.Project

  def project do
    [
      app: :orbital_evidence,
      version: "0.1.0",
      workspace: [tags: [:library, :dev_only]],
      elixir: "~> 1.19",
      elixirc_paths: elixirc_paths(Mix.env()),
      aliases: [
        "test.fast": ["test --exclude exhaustive --exclude integration"],
        precommit: ["cmd ../../tools/gate orbital_evidence"]
      ],
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  def application do
    [extra_applications: [:logger]]
  end

  def cli do
    [preferred_envs: ["orbital.test.shard": :test, "test.fast": :test]]
  end

  defp deps do
    [
      {:orbital_artifact, path: "../orbital_artifact"},
      {:orbital_astro, path: "../orbital_astro"},
      {:orbital_events, path: "../orbital_events"},
      {:orbital_foundation, path: "../orbital_foundation"},
      {:orbital_mission_analysis, path: "../orbital_mission_analysis"},
      {:orbital_workspace_tools,
       path: "../../tools/orbital_workspace_tools", only: [:dev, :test], runtime: false}
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_env), do: ["lib"]
end
