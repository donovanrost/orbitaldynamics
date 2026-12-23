defmodule Mix.Tasks.Compile.Sgp4Rust do
  use Mix.Task.Compiler

  @impl true
  def run(_) do
    target = cargo_target()
    library = Path.join(Mix.Project.app_path(), "priv/sgp4_v2.so")
    helper = Path.expand("../../tools/build_rust_nif", __DIR__)
    args = ["native/sgp4/Cargo.toml", target, "orbital_sgp4", library]

    case System.cmd(helper, args, stderr_to_stdout: true) do
      {out, 0} ->
        if String.ends_with?(out, "unchanged\n"), do: {:noop, []}, else: {:ok, []}

      {output, _} ->
        Mix.raise("SGP4 Rust build failed\n#{output}")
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
    Path.join([root, "cargo", "sgp4"])
  end
end

defmodule OrbitalSgp4.MixProject do
  use Mix.Project

  def project do
    [
      app: :orbital_sgp4,
      version: "0.1.0",
      elixir: "~> 1.19",
      compilers: [:sgp4_rust | Mix.compilers()],
      deps: [
        {:orbital_orbit_data, path: "../orbital_orbit_data"},
        {:orbital_astro, path: "../orbital_astro"},
        {:orbital_foundation, path: "../orbital_foundation"},
        {:orbital_assurance, path: "../orbital_assurance"},
        {:orbital_workspace_tools,
         path: "../../tools/orbital_workspace_tools", only: [:dev, :test], runtime: false}
      ]
    ]
  end

  def application do
    [
      extra_applications: [:logger],
      env: [
        trajectory_providers: [{"sgp4", Orbital.Sgp4.TrajectoryProvider}],
        model_validation_providers: [Orbital.Sgp4.ValidationRecords],
        propagator_backends: [
          [name: "sgp4", module: Orbital.Sgp4.Propagator, validation_id: "propagator.sgp4"]
        ]
      ]
    ]
  end
end
