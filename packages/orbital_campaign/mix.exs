defmodule OrbitalCampaign.MixProject do
  use Mix.Project

  def project do
    [
      app: :orbital_campaign,
      version: "0.1.0",
      workspace: [tags: [:library]],
      elixir: "~> 1.19",
      elixirc_paths: elixirc_paths(Mix.env()),
      test_ignore_filters: [~r"/support/", ~r"/(?:local_search_)?support\.exs$"],
      aliases: [
        "test.fast": ["test --exclude exhaustive --exclude integration"],
        precommit: ["cmd ../../tools/gate orbital_campaign"]
      ],
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  def application do
    [
      extra_applications: [:logger],
      env: [
        artifact_catalogs: [Orbital.Campaign.ArtifactCatalog],
        generated_id_scopes: [Orbital.Campaign.IdentityScopes],
        study_result_artifact_extensions: [Orbital.Campaign.ResultArtifactExtension],
        study_manifest_sections: [Orbital.Campaign.CandidateRefresh.ManifestSection]
      ]
    ]
  end

  def cli do
    [preferred_envs: ["test.fast": :test]]
  end

  defp deps do
    [
      {:orbital_campaign_evidence, path: "../orbital_campaign_evidence"},
      {:orbital_evidence, path: "../orbital_evidence", only: :test},
      {:orbital_optimization, path: "../orbital_optimization"},
      {:orbital_review, path: "../orbital_review"},
      {:orbital_studies, path: "../orbital_studies"},
      {:orbital_workspace_tools,
       path: "../../tools/orbital_workspace_tools", only: [:dev, :test], runtime: false}
    ]
  end

  defp elixirc_paths(:test),
    do: [
      "lib",
      "test/support",
      Path.expand("../orbital_contacts/test/support", __DIR__),
      Path.expand("../orbital_governance/test/support", __DIR__),
      Path.expand("../orbital_link/test/support", __DIR__),
      Path.expand("../orbital_optimization/test/support", __DIR__),
      Path.expand("../orbital_resources/test/support", __DIR__),
      Path.expand("../orbital_studies/test/support", __DIR__),
      Path.expand("../orbital_timeline/test/support", __DIR__)
    ]

  defp elixirc_paths(_env), do: ["lib"]
end
