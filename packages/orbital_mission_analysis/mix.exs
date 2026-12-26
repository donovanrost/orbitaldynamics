defmodule OrbitalMissionAnalysis.MixProject do
  use Mix.Project

  def project do
    [
      app: :orbital_mission_analysis,
      version: "0.1.0",
      elixir: "~> 1.19",
      elixirc_paths: elixirc_paths(Mix.env()),
      aliases: [
        precommit: ["cmd ../../tools/gate orbital_mission_analysis"]
      ],
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  def application do
    [
      extra_applications: [:logger],
      env: [model_validation_providers: [Orbital.MissionAnalysis.Resource.ValidationRecords]]
    ]
  end

  defp deps do
    [
      {:orbital_attitude, path: "../orbital_attitude"},
      {:orbital_artifact, path: "../orbital_artifact"},
      {:orbital_events, path: "../orbital_events"},
      {:orbital_data_storage, path: "../orbital_data_storage"},
      {:orbital_workspace_tools,
       path: "../../tools/orbital_workspace_tools", only: [:dev, :test], runtime: false}
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_env), do: ["lib"]
end
