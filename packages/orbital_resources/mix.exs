defmodule Mix.Tasks.Compile.ResourcesRust do
  use Mix.Task.Compiler

  @impl true
  def run(_) do
    target = cargo_target()
    library = Path.join(Mix.Project.app_path(), "priv/resources_v1.so")
    helper = Path.expand("../../tools/build_rust_nif", __DIR__)
    args = ["native/resources/Cargo.toml", target, "orbital_resources_native", library]

    case System.cmd(helper, args, stderr_to_stdout: true) do
      {out, 0} ->
        if String.ends_with?(out, "unchanged\n"), do: {:noop, []}, else: {:ok, []}

      {output, _} ->
        Mix.raise("Resources Rust build failed\n#{output}")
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
    Path.join([root, "cargo", "resources"])
  end
end

defmodule OrbitalResources.MixProject do
  use Mix.Project

  def project do
    [
      app: :orbital_resources,
      version: "0.1.0",
      elixir: "~> 1.19",
      elixirc_paths: elixirc_paths(Mix.env()),
      compilers: [:resources_rust | Mix.compilers()],
      aliases: [
        precommit: ["cmd ../../tools/gate orbital_resources"]
      ],
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  def application do
    [
      extra_applications: [:logger],
      env: [artifact_catalogs: [Orbital.Resources.ArtifactCatalog]]
    ]
  end

  defp deps do
    [
      {:orbital_activity, path: "../orbital_activity"},
      {:orbital_evidence, path: "../orbital_evidence", only: :test},
      {:orbital_governance, path: "../orbital_governance"},
      {:orbital_link, path: "../orbital_link"},
      {:orbital_data_storage, path: "../orbital_data_storage"},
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
