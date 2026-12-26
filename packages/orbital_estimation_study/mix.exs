defmodule OrbitalEstimationStudy.MixProject do
  use Mix.Project

  def project do
    [
      app: :orbital_estimation_study,
      version: "0.1.0",
      elixir: "~> 1.19",
      elixirc_paths: elixirc_paths(Mix.env()),
      aliases: [
        precommit: ["cmd ../../tools/gate orbital_estimation_study"]
      ],
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  def application do
    [
      extra_applications: [:logger],
      env: [
        artifact_catalogs: [Orbital.EstimationStudy.ArtifactCatalog],
        study_manifest_kinds: [Orbital.EstimationStudy]
      ]
    ]
  end

  defp deps do
    [
      {:orbital_artifact, path: "../orbital_artifact"},
      {:orbital_astro, path: "../orbital_astro"},
      {:orbital_foundation, path: "../orbital_foundation"},
      {:orbital_ccsds, path: "../orbital_ccsds"},
      {:orbital_estimation, path: "../orbital_estimation"},
      {:orbital_studies, path: "../orbital_studies"},
      {:orbital_workspace_tools,
       path: "../../tools/orbital_workspace_tools", only: [:dev, :test], runtime: false}
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_env), do: ["lib"]
end
