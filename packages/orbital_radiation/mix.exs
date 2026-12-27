defmodule Mix.Tasks.Compile.RadiationRust do
  use Mix.Task.Compiler

  @impl true
  def run(_) do
    target = cargo_target()
    library = Path.join(Mix.Project.app_path(), "priv/radiation.so")
    helper = Path.expand("../../tools/build_rust_nif", __DIR__)
    args = ["native/radiation/Cargo.toml", target, "orbital_radiation", library]

    case System.cmd(helper, args, stderr_to_stdout: true) do
      {out, 0} ->
        if String.ends_with?(out, "unchanged\n"), do: {:noop, []}, else: {:ok, []}

      {output, _} ->
        Mix.raise("Radiation Rust build failed\n#{output}")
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
    Path.join([root, "cargo", "radiation"])
  end
end

defmodule OrbitalRadiation.MixProject do
  use Mix.Project

  def project do
    [
      app: :orbital_radiation,
      elixirc_paths: if(Mix.env() == :test, do: ["lib", "test/support"], else: ["lib"]),
      version: "0.1.0",
      elixir: "~> 1.19",
      compilers: [:radiation_rust | Mix.compilers()],
      deps: [
        {:orbital_events, path: "../orbital_events"},
        {:orbital_astro, path: "../orbital_astro"},
        {:orbital_foundation, path: "../orbital_foundation"},
        {:orbital_workspace_tools,
         path: "../../tools/orbital_workspace_tools", only: [:dev, :test], runtime: false}
      ]
    ]
  end

  def application, do: [extra_applications: [:logger, :crypto]]
end
