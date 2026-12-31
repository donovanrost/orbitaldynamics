defmodule Mix.Tasks.Compile.ReplanningRust do
  use Mix.Task.Compiler

  @impl true
  def run(_) do
    library = Path.join(Mix.Project.app_path(), "priv/repair.so")
    helper = Path.expand("../../tools/build_rust_nif", __DIR__)
    args = ["native/repair/Cargo.toml", target(), "orbital_replanning_repair_nif", library]

    case System.cmd(helper, args, stderr_to_stdout: true) do
      {out, 0} -> if String.ends_with?(out, "unchanged\n"), do: {:noop, []}, else: {:ok, []}
      {output, _} -> Mix.raise("Repair Rust build failed\n#{output}")
    end
  end

  @impl true
  def clean, do: File.rm_rf!(target())

  defp target do
    build = Mix.Project.build_path()
    root = if System.get_env("MIX_BUILD_PATH"), do: build, else: Path.dirname(build)
    Path.join([root, "cargo", "repair"])
  end
end

defmodule OrbitalReplanning.MixProject do
  use Mix.Project

  def project do
    [
      app: :orbital_replanning,
      version: "0.1.0",
      elixir: "~> 1.19",
      compilers: [:replanning_rust | Mix.compilers()],
      elixirc_paths: elixirc_paths(Mix.env()),
      test_ignore_filters: [~r"/support/", ~r"/(?:local_search_)?support\.exs$"],
      aliases: [
        precommit: ["cmd ../../tools/gate orbital_replanning"]
      ],
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  def application do
    [
      extra_applications: [:logger],
      env: [
        artifact_catalogs: [Orbital.Replanning.ArtifactCatalog],
        handoff_row_checks: [Orbital.Replanning.HandoffManifest.RowChecks]
      ]
    ]
  end

  defp deps do
    [
      {:orbital_campaign, path: "../orbital_campaign"},
      {:orbital_evidence, path: "../orbital_evidence", only: :test},
      {:orbital_replanning_evidence, path: "../orbital_replanning_evidence"},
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
      Path.expand("../orbital_campaign/test/support", __DIR__),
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
