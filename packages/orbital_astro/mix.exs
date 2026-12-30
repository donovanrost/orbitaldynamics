defmodule Mix.Tasks.Compile.AstroRust do
  use Mix.Task.Compiler

  @impl true
  def run(_) do
    if Enum.map(builds(), &build/1) |> Enum.all?(&(&1 == :noop)),
      do: {:noop, []},
      else: {:ok, []}
  end

  defp build({name, crate, target}) do
    library = Path.join(Mix.Project.app_path(), "priv/#{name}_v1.so")
    helper = Path.expand("../../tools/build_rust_nif", __DIR__)
    args = ["native/#{name}/Cargo.toml", target, crate, library]

    case System.cmd(helper, args, stderr_to_stdout: true) do
      {out, 0} -> if String.ends_with?(out, "unchanged\n"), do: :noop, else: :ok
      {output, _} -> Mix.raise("#{name} Rust build failed\n#{output}")
    end
  end

  @impl true
  def clean do
    for {_, _, target} <- builds(), do: File.rm_rf!(target)
    :ok
  end

  defp builds do
    build = Mix.Project.build_path()
    root = if System.get_env("MIX_BUILD_PATH"), do: build, else: Path.dirname(build)

    [
      {"surface_forces", "orbital_surface_forces", Path.join([root, "cargo", "surface_forces"])},
      {"earth_orientation", "orbital_earth_orientation",
       Path.join([root, "cargo", "earth_orientation"])},
      {"numerical", "orbital_numerical_nif", Path.join([root, "cargo", "numerical"])},
      {"ephemeris", "orbital_ephemeris_nif", Path.join([root, "cargo", "ephemeris"])}
    ]
  end
end

defmodule OrbitalAstro.MixProject do
  use Mix.Project

  def project do
    [
      app: :orbital_astro,
      version: "0.1.0",
      elixir: "~> 1.19",
      compilers: [:astro_rust | Mix.compilers()],
      elixirc_paths: elixirc_paths(Mix.env()),
      aliases: [
        precommit: ["cmd ../../tools/gate orbital_astro"]
      ],
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  def application do
    [
      mod: {Orbital.Astro.Application, []},
      extra_applications: [:logger],
      env: [
        artifact_catalogs: [Orbital.Astro.ArtifactCatalog],
        model_validation_providers: [
          Orbital.Astro.Propagators.ValidationRecords,
          Orbital.Astro.Environment.GeometryValidationRecords
        ]
      ]
    ]
  end

  defp deps do
    [
      {:orbital_assurance, path: "../orbital_assurance"},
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
