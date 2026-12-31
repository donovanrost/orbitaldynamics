defmodule Mix.Tasks.Compile.ManeuverDesignRust do
  use Mix.Task.Compiler

  @impl true
  def run(_) do
    library = Path.join(Mix.Project.app_path(), "priv/maneuver_design.so")
    helper = Path.expand("../../tools/build_rust_nif", __DIR__)

    args = [
      "native/maneuver_design/Cargo.toml",
      target(),
      "orbital_maneuver_design_nif",
      library
    ]

    case System.cmd(helper, args, stderr_to_stdout: true) do
      {out, 0} -> if String.ends_with?(out, "unchanged\n"), do: {:noop, []}, else: {:ok, []}
      {output, _} -> Mix.raise("maneuver_design Rust build failed\n#{output}")
    end
  end

  @impl true
  def clean, do: File.rm_rf!(target())

  defp target do
    build = Mix.Project.build_path()
    root = if System.get_env("MIX_BUILD_PATH"), do: build, else: Path.dirname(build)
    Path.join([root, "cargo", "maneuver_design"])
  end
end

defmodule OrbitalManeuverDesign.MixProject do
  use Mix.Project

  def project do
    [
      app: :orbital_maneuver_design,
      version: "0.1.0",
      elixir: "~> 1.19",
      compilers: [:maneuver_design_rust | Mix.compilers()],
      elixirc_paths: elixirc_paths(Mix.env()),
      aliases: [
        precommit: ["cmd ../../tools/gate orbital_maneuver_design"]
      ],
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  def application do
    [
      extra_applications: [:logger, :crypto],
      env: [artifact_catalogs: [Orbital.ManeuverDesign.ArtifactCatalog]]
    ]
  end

  defp deps do
    [
      {:orbital_propulsion, path: "../orbital_propulsion"},
      {:orbital_astro, path: "../orbital_astro"},
      {:orbital_ccsds, path: "../orbital_ccsds"},
      {:orbital_workspace_tools,
       path: "../../tools/orbital_workspace_tools", only: [:dev, :test], runtime: false}
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_env), do: ["lib"]
end
