defmodule OrbitalBench.MixProject do
  use Mix.Project

  def project do
    [
      app: :orbital_bench,
      version: "0.1.0",
      elixir: "~> 1.19",
      elixirc_paths: elixirc_paths(Mix.env()),
      aliases: [
        precommit: ["cmd ../../tools/gate orbital_bench"]
      ],
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  def application do
    [
      extra_applications: [:logger],
      env: [artifact_catalogs: [Orbital.Bench.ArtifactCatalog]]
    ]
  end

  defp deps do
    [
      {:orbital_attitude, path: "../orbital_attitude"},
      {:exla, "~> 0.11", optional: true},
      {:orbital_artifact, path: "../orbital_artifact"},
      {:orbital_astro, path: "../orbital_astro"},
      {:orbital_ccsds, path: "../orbital_ccsds"},
      {:orbital_campaign, path: "../orbital_campaign", only: :test},
      {:orbital_components, path: "../orbital_components"},
      {:orbital_contacts, path: "../orbital_contacts"},
      {:orbital_estimation, path: "../orbital_estimation", only: :test},
      {:orbital_evidence, path: "../orbital_evidence", only: :test},
      {:orbital_foundation, path: "../orbital_foundation"},
      {:orbital_maneuver_design, path: "../orbital_maneuver_design", only: :test},
      {:orbital_mission_analysis, path: "../orbital_mission_analysis"},
      {:orbital_mission_reference, path: "../orbital_mission_reference"},
      {:orbital_mission_verification, path: "../orbital_mission_verification"},
      {:orbital_propagators_nx, path: "../orbital_propagators_nx"},
      {:orbital_reflector, path: "../orbital_reflector"},
      {:orbital_replanning, path: "../orbital_replanning", only: :test},
      {:orbital_studies, path: "../orbital_studies"},
      {:orbital_timeline, path: "../orbital_timeline", only: :test},
      {:orbital_workspace_tools,
       path: "../../tools/orbital_workspace_tools", only: [:dev, :test], runtime: false}
    ]
  end

  # Cross-check tests reuse the reference app's shared plan fixture.
  defp elixirc_paths(:test),
    do: [
      "lib",
      "test/support",
      "dev/support",
      Path.expand("../orbital_attitude/test/support/baseline", __DIR__),
      Path.expand("../orbital_campaign/test/support", __DIR__),
      Path.expand("../orbital_contacts/test/support", __DIR__),
      Path.expand("../orbital_governance/test/support", __DIR__),
      Path.expand("../orbital_link/test/support", __DIR__),
      Path.expand("../orbital_mission_reference/test/support", __DIR__),
      Path.expand("../orbital_optimization/test/support", __DIR__),
      Path.expand("../orbital_replanning/test/support", __DIR__),
      Path.expand("../orbital_resources/test/support", __DIR__),
      Path.expand("../orbital_studies/test/support", __DIR__),
      Path.expand("../orbital_timeline/test/support", __DIR__)
    ]

  defp elixirc_paths(_env), do: ["lib"]
end
