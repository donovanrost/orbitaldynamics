defmodule Mix.Tasks.Compile.OptimizationRust do
  use Mix.Task.Compiler

  @impl true
  def run(_) do
    results = Enum.map(["ranking", "search"], &build/1)
    if {:ok, []} in results, do: {:ok, []}, else: {:noop, []}
  end

  defp build(name) do
    target = cargo_target(name)
    library = Path.join(Mix.Project.app_path(), "priv/#{name}.so")
    helper = Path.expand("../../tools/build_rust_nif", __DIR__)
    args = ["native/#{name}/Cargo.toml", target, "orbital_optimization_#{name}_nif", library]

    case System.cmd(helper, args, stderr_to_stdout: true) do
      {out, 0} ->
        if String.ends_with?(out, "unchanged\n"), do: {:noop, []}, else: {:ok, []}

      {output, _} ->
        Mix.raise("Optimization #{name} Rust build failed\n#{output}")
    end
  end

  @impl true
  def clean do
    for name <- ["ranking", "search"], do: File.rm_rf!(cargo_target(name))
    :ok
  end

  defp cargo_target(name) do
    build = Mix.Project.build_path()
    root = if System.get_env("MIX_BUILD_PATH"), do: build, else: Path.dirname(build)
    Path.join([root, "cargo", name])
  end
end

defmodule OrbitalOptimization.MixProject do
  use Mix.Project

  def project do
    [
      app: :orbital_optimization,
      version: "0.1.0",
      elixir: "~> 1.19",
      compilers: [:optimization_rust | Mix.compilers()],
      elixirc_paths: elixirc_paths(Mix.env()),
      aliases: [
        precommit: ["cmd ../../tools/gate orbital_optimization"]
      ],
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  def application do
    [
      extra_applications: [:logger],
      env: [artifact_catalogs: [Orbital.Optimization.ArtifactCatalog]]
    ]
  end

  defp deps do
    [
      {:orbital_artifact, path: "../orbital_artifact"},
      {:orbital_astro, path: "../orbital_astro"},
      {:orbital_evidence, path: "../orbital_evidence", only: :test},
      {:orbital_foundation, path: "../orbital_foundation"},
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
