defmodule OrbitalDynamics.MixProject do
  use Mix.Project

  def project do
    [
      app: :orbital_dynamics,
      version: "0.1.0",
      workspace: [tags: [:library]],
      elixir: "~> 1.19",
      elixirc_paths: elixirc_paths(Mix.env()),
      test_ignore_filters: [~r"/support/", ~r"/(?:local_search_)?support\.exs$"],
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
      # The contract catalogue behind OrbitalDynamics.ContractRegistry.
      env: [
        artifact_contract_registry: OrbitalDynamics.Contracts,
        artifact_catalogs: [
          OrbitalDynamics.Contracts.CentralCatalog,
          OrbitalDynamics.SpecCatalog
        ],
        study_manifest_sections: [OrbitalDynamics.CandidateRefresh.ManifestSection],
        study_result_artifact_extensions: [OrbitalDynamics.StudyResultArtifact.DynamicsExtension]
      ]
    ]
  end

  def cli do
    [
      preferred_envs: [
        "orbital_dynamics.test.shard": :test,
        "test.fast": :test,
        precommit: :test
      ]
    ]
  end

  defp deps do
    [
      {:orbital_artifact, path: "../orbital_artifact"},
      {:orbital_astro, path: "../orbital_astro"},
      {:orbital_assurance, path: "../orbital_assurance"},
      {:orbital_events, path: "../orbital_events"},
      {:orbital_foundation, path: "../orbital_foundation"},
      {:orbital_lineage, path: "../orbital_lineage"},
      {:orbital_mission_analysis, path: "../orbital_mission_analysis"},
      {:orbital_mission_reference, path: "../orbital_mission_reference", only: :test},
      {:orbital_optimization, path: "../orbital_optimization"},
      {:orbital_orbit_data, path: "../orbital_orbit_data"},
      {:orbital_planning, path: "../orbital_planning"},
      {:orbital_propagators_nx, path: "../orbital_propagators_nx"},
      {:orbital_studies, path: "../orbital_studies"},
      # Optional dependencies of a path dependency are not built unless the top project lists them.
      {:exla, "~> 0.11", optional: true},
      {:orbital_workspace_tools,
       path: "../../tools/orbital_workspace_tools", only: [:dev, :test], runtime: false}
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]

  defp elixirc_paths(_env), do: ["lib"]
end
