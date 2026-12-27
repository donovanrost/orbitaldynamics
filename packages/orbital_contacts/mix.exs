defmodule Mix.Tasks.Compile.NetworkRust do
  use Mix.Task.Compiler

  @impl true
  def run(_) do
    target = cargo_target()
    library = Path.join(Mix.Project.app_path(), "priv/network.so")
    helper = Path.expand("../../tools/build_rust_nif", __DIR__)
    args = ["native/network/Cargo.toml", target, "orbital_network", library]

    case System.cmd(helper, args, stderr_to_stdout: true) do
      {out, 0} ->
        if String.ends_with?(out, "unchanged\n"), do: {:noop, []}, else: {:ok, []}

      {output, _} ->
        Mix.raise("Network Rust build failed\n#{output}")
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
    Path.join([root, "cargo", "network"])
  end
end

defmodule OrbitalContacts.MixProject do
  use Mix.Project

  def project do
    [
      app: :orbital_contacts,
      version: "0.1.0",
      elixir: "~> 1.19",
      compilers: [:network_rust | Mix.compilers()],
      elixirc_paths: elixirc_paths(Mix.env()),
      aliases: [
        precommit: ["cmd ../../tools/gate orbital_contacts"]
      ],
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  def application do
    [
      extra_applications: [:logger],
      env: [artifact_catalogs: [Orbital.Contacts.ArtifactCatalog]]
    ]
  end

  defp deps do
    [
      {:orbital_evidence, path: "../orbital_evidence", only: :test},
      {:orbital_resources, path: "../orbital_resources"},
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
