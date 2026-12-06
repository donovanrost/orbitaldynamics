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
      env: [
        artifact_catalogs: [
          OrbitalDynamics.Contracts.CentralCatalog,
          OrbitalDynamics.SpecCatalog
        ],
        study_result_artifact_extensions: [OrbitalDynamics.StudyResultArtifact.DynamicsExtension]
      ]
    ]
  end

  def cli do
    [
      preferred_envs: [
        "test.fast": :test,
        precommit: :test
      ]
    ]
  end

  defp deps do
    [
      {:orbital_activity, path: "../orbital_activity"},
      {:orbital_artifact, path: "../orbital_artifact"},
      {:orbital_assurance, path: "../orbital_assurance"},
      {:orbital_astro, path: "../orbital_astro"},
      {:orbital_cadence, path: "../orbital_cadence"},
      {:orbital_campaign, path: "../orbital_campaign"},
      {:orbital_campaign_evidence, path: "../orbital_campaign_evidence"},
      {:orbital_contacts, path: "../orbital_contacts"},
      {:orbital_events, path: "../orbital_events"},
      {:orbital_evidence, path: "../orbital_evidence", only: :test},
      {:orbital_foundation, path: "../orbital_foundation"},
      {:orbital_governance, path: "../orbital_governance"},
      {:orbital_lineage, path: "../orbital_lineage"},
      {:orbital_link, path: "../orbital_link"},
      {:orbital_mission_analysis, path: "../orbital_mission_analysis"},
      {:orbital_mission_reference, path: "../orbital_mission_reference", only: :test},
      {:orbital_optimization, path: "../orbital_optimization"},
      {:orbital_orbit_data, path: "../orbital_orbit_data"},
      {:orbital_propagators_nx, path: "../orbital_propagators_nx"},
      {:orbital_replanning, path: "../orbital_replanning"},
      {:orbital_resources, path: "../orbital_resources"},
      {:orbital_review, path: "../orbital_review"},
      {:orbital_studies, path: "../orbital_studies"},
      {:orbital_timeline, path: "../orbital_timeline"},
      # Optional dependencies of a path dependency are not built unless the top project lists them.
      {:exla, "~> 0.11", optional: true},
      {:orbital_workspace_tools,
       path: "../../tools/orbital_workspace_tools", only: [:dev, :test], runtime: false}
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]

  defp elixirc_paths(_env), do: ["lib"]
end
