defmodule Mix.Tasks.Compile.Pc3dRust do
  use Mix.Task.Compiler

  @impl true
  def run(_) do
    target = cargo_target()
    library = Path.join(Mix.Project.app_path(), "priv/pc3d.so")
    helper = Path.expand("../../tools/build_rust_nif", __DIR__)
    args = ["native/pc3d/Cargo.toml", target, "orbital_pc3d", library]

    case System.cmd(helper, args, stderr_to_stdout: true) do
      {out, 0} ->
        if String.ends_with?(out, "unchanged\n"), do: {:noop, []}, else: {:ok, []}

      {output, _} ->
        Mix.raise("Pc3D Rust build failed\n#{output}")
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
    Path.join([root, "cargo", "pc3d"])
  end
end

defmodule OrbitalConjunction.MixProject do
  use Mix.Project

  def application,
    do: [
      env: [
        artifact_catalogs: [Orbital.Conjunction.ArtifactCatalog],
        model_validation_providers: [Orbital.Conjunction.ValidationRecords]
      ]
    ]

  def project do
    [
      app: :orbital_conjunction,
      version: "0.1.0",
      elixir: "~> 1.19",
      compilers: [:pc3d_rust | Mix.compilers()],
      deps: [
        {:orbital_artifact, path: "../orbital_artifact"},
        {:orbital_astro, path: "../orbital_astro"},
        {:orbital_ccsds, path: "../orbital_ccsds"},
        {:orbital_assurance, path: "../orbital_assurance"},
        {:orbital_foundation, path: "../orbital_foundation"},
        {:orbital_workspace_tools,
         path: "../../tools/orbital_workspace_tools", only: [:dev, :test], runtime: false}
      ]
    ]
  end
end
