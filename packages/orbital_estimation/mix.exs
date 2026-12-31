defmodule Mix.Tasks.Compile.EstimationRust do
  use Mix.Task.Compiler

  @impl true
  def run(_) do
    library = Path.join(Mix.Project.app_path(), "priv/estimation.so")
    helper = Path.expand("../../tools/build_rust_nif", __DIR__)
    args = ["native/estimation/Cargo.toml", target(), "orbital_estimation_nif", library]

    case System.cmd(helper, args, stderr_to_stdout: true) do
      {out, 0} -> if String.ends_with?(out, "unchanged\n"), do: {:noop, []}, else: {:ok, []}
      {output, _} -> Mix.raise("Estimation Rust build failed\n#{output}")
    end
  end

  @impl true
  def clean, do: File.rm_rf!(target())

  defp target do
    build = Mix.Project.build_path()
    root = if System.get_env("MIX_BUILD_PATH"), do: build, else: Path.dirname(build)
    Path.join([root, "cargo", "estimation"])
  end
end

defmodule OrbitalEstimation.MixProject do
  use Mix.Project

  def project do
    [
      app: :orbital_estimation,
      version: "0.1.0",
      elixir: "~> 1.19",
      compilers: [:estimation_rust | Mix.compilers()],
      elixirc_paths: elixirc_paths(Mix.env()),
      aliases: [
        precommit: ["cmd ../../tools/gate orbital_estimation"]
      ],
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  def application do
    [
      extra_applications: [:logger],
      env: [artifact_catalogs: [Orbital.Estimation.Evidence.Catalog]]
    ]
  end

  defp deps do
    [
      {:orbital_artifact, path: "../orbital_artifact"},
      {:orbital_ccsds, path: "../orbital_ccsds"},
      {:orbital_astro, path: "../orbital_astro"},
      {:orbital_workspace_tools,
       path: "../../tools/orbital_workspace_tools", only: [:dev, :test], runtime: false}
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_env), do: ["lib"]
end
