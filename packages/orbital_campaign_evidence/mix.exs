defmodule OrbitalCampaignEvidence.MixProject do
  use Mix.Project

  def project do
    [
      app: :orbital_campaign_evidence,
      version: "0.1.0",
      workspace: [tags: [:library]],
      elixir: "~> 1.19",
      elixirc_paths: elixirc_paths(Mix.env()),
      aliases: [
        "test.fast": ["test --exclude exhaustive --exclude integration"],
        precommit: ["cmd ../../tools/gate orbital_campaign_evidence"]
      ],
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  def application do
    [extra_applications: [:logger]]
  end

  def cli do
    [preferred_envs: ["test.fast": :test]]
  end

  defp deps do
    [
      {:orbital_contacts, path: "../orbital_contacts"},
      {:orbital_lineage, path: "../orbital_lineage"},
      {:orbital_orbit_data, path: "../orbital_orbit_data"},
      {:orbital_timeline, path: "../orbital_timeline"},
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
