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
        artifact_catalogs: [OrbitalDynamics.Campaign.ArtifactCatalog],
        study_result_artifact_extensions: [OrbitalDynamics.StudyResultArtifact.DynamicsExtension],
        study_manifest_sections: [OrbitalDynamics.CandidateRefresh.ManifestSection]
      ]
    ]
  end

  def cli do
    [preferred_envs: ["test.fast": :test]]
  end

  defp deps do
    [
      {:orbital_campaign_evidence, path: "../orbital_campaign_evidence"},
      {:orbital_optimization, path: "../orbital_optimization"},
      {:orbital_review, path: "../orbital_review"},
      {:orbital_studies, path: "../orbital_studies"},
      {:orbital_workspace_tools,
       path: "../../tools/orbital_workspace_tools", only: [:dev, :test], runtime: false}
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_env), do: ["lib"]
end
