defmodule Mix.Tasks.Compile.FeasibilityRust do
  use Mix.Task.Compiler

  @impl true
  def run(_) do
    target = cargo_target()
    library = Path.join(Mix.Project.app_path(), "priv/feasibility.so")
    helper = Path.expand("../../tools/build_rust_nif", __DIR__)
    args = ["native/feasibility/Cargo.toml", target, "orbital_campaign_feasibility_nif", library]

    case System.cmd(helper, args, stderr_to_stdout: true) do
      {out, 0} ->
        if String.ends_with?(out, "unchanged\n"), do: {:noop, []}, else: {:ok, []}

      {output, _} ->
        Mix.raise("Campaign feasibility Rust build failed\n#{output}")
    end
  end

  @impl true
  def clean do
    File.rm_rf!(cargo_target())
    :ok
  end

  defp cargo_target do
    build = Mix.Project.build_path()
    root = if System.get_env("MIX_BUILD_PATH"), do: build, else: Path.dirname(build)
    Path.join([root, "cargo", "feasibility"])
  end
end

defmodule OrbitalCampaign.MixProject do
  use Mix.Project

  def project do
    [
      app: :orbital_campaign,
      version: "0.1.0",
      elixir: "~> 1.19",
      compilers: [:feasibility_rust | Mix.compilers()],
      elixirc_paths: elixirc_paths(Mix.env()),
      test_ignore_filters: [~r"/support/", ~r"/(?:local_search_)?support\.exs$"],
      aliases: [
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
