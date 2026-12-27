defmodule OrbitalDynamics.MixProject do
  use Mix.Project

  def project do
    [
      app: :orbital_dynamics,
      version: "0.1.0",
      elixir: "~> 1.19",
      elixirc_paths: elixirc_paths(Mix.env()),
      test_ignore_filters: [~r"/support/", ~r"/(?:local_search_)?support\.exs$"],
      aliases: [
        precommit: [
          "compile --warnings-as-errors",
          "format",
          "orbital.layers",
          "test"
        ]
      ],
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  def application do
    [
      extra_applications: [:logger]
    ]
  end

  def cli do
    [
      preferred_envs: [
        precommit: :test,
        "orbital_dynamics.schema.publish": :test
      ]
    ]
  end

  defp deps do
    [
      {:orbital_attitude, path: "../orbital_attitude"},
      {:orbital_activity, path: "../orbital_activity"},
      {:orbital_artifact, path: "../orbital_artifact"},
      {:orbital_assurance, path: "../orbital_assurance"},
      {:orbital_astro, path: "../orbital_astro"},
      {:orbital_ccsds, path: "../orbital_ccsds"},
      {:orbital_bench, path: "../orbital_bench", only: [:dev, :test]},
      {:orbital_cadence, path: "../orbital_cadence"},
      {:orbital_campaign, path: "../orbital_campaign"},
      {:orbital_components, path: "../orbital_components"},
      {:orbital_conjunction, path: "../orbital_conjunction"},
      {:orbital_contacts, path: "../orbital_contacts"},
      {:orbital_coverage, path: "../orbital_coverage"},
      {:orbital_deployment, path: "../orbital_deployment"},
      {:orbital_lifetime, path: "../orbital_lifetime"},
      {:orbital_radiation, path: "../orbital_radiation"},
      {:orbital_estimation_study, path: "../orbital_estimation_study"},
      {:orbital_estimation, path: "../orbital_estimation"},
      {:orbital_events, path: "../orbital_events"},
      {:orbital_evidence, path: "../orbital_evidence", only: :test},
      {:orbital_foundation, path: "../orbital_foundation"},
      {:orbital_governance, path: "../orbital_governance"},
      {:orbital_link, path: "../orbital_link"},
      {:orbital_propulsion, path: "../orbital_propulsion"},
      {:orbital_maneuver_design, path: "../orbital_maneuver_design"},
      {:orbital_mission_analysis, path: "../orbital_mission_analysis"},
      {:orbital_mission_reference, path: "../orbital_mission_reference", only: [:dev, :test]},
      {:orbital_optimization, path: "../orbital_optimization"},
      {:orbital_orbit_data, path: "../orbital_orbit_data"},
      {:orbital_sgp4, path: "../orbital_sgp4"},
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

  # Test support of the lower packages is shared by adding its directory (absolute: Mix needs that
  # for directories outside the project).
  defp elixirc_paths(:test),
    do: [
      "lib",
      "test/support",
      Path.expand("../orbital_bench/test/support", __DIR__),
      Path.expand("../orbital_campaign/test/support", __DIR__),
      Path.expand("../orbital_contacts/test/support", __DIR__),
      Path.expand("../orbital_governance/test/support", __DIR__),
      Path.expand("../orbital_link/test/support", __DIR__),
      Path.expand("../orbital_optimization/test/support", __DIR__),
      Path.expand("../orbital_replanning/test/support", __DIR__),
      Path.expand("../orbital_resources/test/support", __DIR__),
      Path.expand("../orbital_studies/test/support", __DIR__),
      Path.expand("../orbital_timeline/test/support", __DIR__)
    ]

  defp elixirc_paths(_env), do: ["lib"]
end
