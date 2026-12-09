defmodule Mix.Tasks.Compile.Sgp4Native do
  use Mix.Task.Compiler

  @impl true
  def run(_) do
    compiler =
      System.find_executable(System.get_env("CXX", "c++")) ||
        Mix.raise("SGP4 needs a C++ compiler (CXX)")

    {version, 0} = System.cmd(compiler, ["--version"])
    include = Path.join(:code.root_dir(), "erts-#{:erlang.system_info(:version)}/include")

    unless File.exists?(Path.join(include, "erl_nif.h")),
      do: Mix.raise("SGP4 needs OTP headers in #{include}")

    platform = if :os.type() == {:unix, :darwin}, do: ["-undefined", "dynamic_lookup"], else: []

    flags =
      ["-std=c++17", "-O2", "-ffp-contract=off", "-fPIC", "-shared", "-I#{include}"] ++ platform

    sources = ~w(native/sgp4_nif.cpp native/vallado/SGP4.cpp)

    digest =
      :crypto.hash(:sha256, [
        version,
        flags,
        Enum.map(sources ++ ["native/vallado/SGP4.h"], &File.read!/1)
      ])
      |> Base.encode16()

    priv = Path.join(Mix.Project.app_path(), "priv")
    target = Path.join(priv, "sgp4_native.so")
    stamp = target <> ".sha256"

    if File.regular?(target) and File.read(stamp) == {:ok, digest} do
      {:noop, []}
    else
      File.mkdir_p!(priv)
      tmp = target <> ".#{System.pid()}"

      case System.cmd(compiler, flags ++ sources ++ ["-o", tmp], stderr_to_stdout: true) do
        {_, 0} ->
          File.rename!(tmp, target)
          File.write!(stamp, digest)
          {:ok, []}

        {out, _} ->
          Mix.raise("SGP4 native compilation failed\n#{out}")
      end
    end
  end
end

defmodule OrbitalSgp4.MixProject do
  use Mix.Project

  def project do
    [
      app: :orbital_sgp4,
      version: "0.1.0",
      elixir: "~> 1.19",
      compilers: [:sgp4_native | Mix.compilers()],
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
        model_validation_providers: [Orbital.Sgp4.ValidationRecords],
        propagator_backends: [
          [name: "sgp4", module: Orbital.Sgp4.Propagator, validation_id: "propagator.sgp4"]
        ]
      ]
    ]
  end
end
