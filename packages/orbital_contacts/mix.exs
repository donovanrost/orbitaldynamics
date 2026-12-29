defmodule Mix.Tasks.Compile.ContactsRust do
  use Mix.Task.Compiler

  @impl true
  def run(_) do
    results = Enum.map(adapters(), &build/1)
    if :ok in results, do: {:ok, []}, else: {:noop, []}
  end

  defp build({name, crate, target}) do
    library = Path.join(Mix.Project.app_path(), "priv/#{name}.so")
    helper = Path.expand("../../tools/build_rust_nif", __DIR__)
    args = ["native/#{name}/Cargo.toml", target, crate, library]

    case System.cmd(helper, args, stderr_to_stdout: true) do
      {out, 0} -> if String.ends_with?(out, "unchanged\n"), do: :noop, else: :ok
      {output, _} -> Mix.raise("#{name} Rust build failed\n#{output}")
    end
  end

  @impl true
  def clean do
    Enum.each(adapters(), fn {_, _, target} -> File.rm_rf!(target) end)
  end

  defp adapters() do
    build = Mix.Project.build_path()
    root = if System.get_env("MIX_BUILD_PATH"), do: build, else: Path.dirname(build)

    [
      {"network", "orbital_network", Path.join([root, "cargo", "network"])},
      {"contention", "orbital_contacts_contention_nif", Path.join([root, "cargo", "contention"])},
      {"capacity", "orbital_contacts_capacity_nif", Path.join([root, "cargo", "capacity"])}
    ]
  end
end

defmodule OrbitalContacts.MixProject do
  use Mix.Project

  def project do
    [
      app: :orbital_contacts,
      version: "0.1.0",
      elixir: "~> 1.19",
      compilers: [:contacts_rust | Mix.compilers()],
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
