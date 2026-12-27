defmodule Mix.Tasks.Compile.CrosslinkRust do
  use Mix.Task.Compiler

  @impl true
  def run(_) do
    target = cargo_target()
    library = Path.join(Mix.Project.app_path(), "priv/crosslink.so")
    helper = Path.expand("../../tools/build_rust_nif", __DIR__)
    args = ["native/crosslink/Cargo.toml", target, "orbital_crosslink", library]

    case System.cmd(helper, args, stderr_to_stdout: true) do
      {out, 0} ->
        if String.ends_with?(out, "unchanged\n"), do: {:noop, []}, else: {:ok, []}

      {output, _} ->
        Mix.raise("Crosslink Rust build failed\n#{output}")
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
    Path.join([root, "cargo", "crosslink"])
  end
end

defmodule OrbitalEvents.MixProject do
  use Mix.Project

  def project do
    [
      app: :orbital_events,
      version: "0.1.0",
      elixir: "~> 1.19",
      compilers: [:crosslink_rust | Mix.compilers()],
      elixirc_paths: elixirc_paths(Mix.env()),
      aliases: [
        precommit: ["cmd ../../tools/gate orbital_events"]
      ],
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  def application do
    [
      extra_applications: [:logger],
      env: [model_validation_providers: [Orbital.Events.ValidationRecords]]
    ]
  end

  defp deps do
    [
      {:orbital_assurance, path: "../orbital_assurance"},
      {:orbital_astro, path: "../orbital_astro"},
      {:orbital_workspace_tools,
       path: "../../tools/orbital_workspace_tools", only: [:dev, :test], runtime: false}
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_env), do: ["lib"]
end
