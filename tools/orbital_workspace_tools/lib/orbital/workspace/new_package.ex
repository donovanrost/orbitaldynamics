defmodule Orbital.Workspace.NewPackage do
  @moduledoc """
  Generates a workspace package (`mix orbital.new_package`) and registers it in `packages.exs`.
  """

  alias Orbital.Workspace.Packages

  @tools_dep """
        {:orbital_workspace_tools,
         path: "../../tools/orbital_workspace_tools", only: [:dev, :test], runtime: false}\
  """

  @doc """
  Creates `packages/NAME` below `root`. Returns the list of created paths (relative to root).

  Options: `deps:` (list of package names), `dev_only:` (boolean). Raises `Mix.Error` when the
  name is malformed, the directory exists, a dependency is unknown, or the dependencies are not
  allowed by an existing `packages.exs` entry.
  """
  @spec create(Path.t(), String.t(), keyword()) :: [Path.t()]
  def create(root, name, opts \\ []) do
    deps = opts |> Keyword.get(:deps, []) |> Enum.map(&String.trim/1) |> Enum.sort()
    dev_only? = Keyword.get(opts, :dev_only, false)
    dir = Path.join([root, "packages", name])

    validate_name!(name)
    if File.exists?(dir), do: raise(Mix.Error, message: "packages/#{name} already exists")

    registry = Packages.load_registry(root)
    validate_deps!(root, registry, name, deps)
    register!(root, registry, name, deps, dev_only?)

    namespace = namespace(name)
    module_path = namespace |> Macro.underscore()

    files = [
      {"mix.exs", mix_exs(name, deps, dev_only?)},
      {".formatter.exs", formatter()},
      {"layers.exs", layers(name, module_path)},
      {"README.md", readme(name, namespace, deps, dev_only?)},
      {"test/test_helper.exs", "ExUnit.start()\n"},
      {"lib/#{module_path}.ex", root_module(name, namespace)}
    ]

    for {relative, content} <- files do
      path = Path.join(dir, relative)
      File.mkdir_p!(Path.dirname(path))
      File.write!(path, content)
      Path.join(["packages", name, relative])
    end
  end

  @doc "The module namespace for a package: `orbital_mission_analysis` is `Orbital.MissionAnalysis`."
  @spec namespace(String.t()) :: String.t()
  def namespace("orbital_" <> rest), do: "Orbital." <> Macro.camelize(rest)

  defp validate_name!(name) do
    unless name =~ ~r/\Aorbital_[a-z][a-z0-9_]*\z/,
      do:
        raise(Mix.Error,
          message: "package name must look like orbital_<name>, got #{inspect(name)}"
        )

    if name == "orbital_dynamics",
      do: raise(Mix.Error, message: "orbital_dynamics exists already")
  end

  defp validate_deps!(root, registry, name, deps) do
    existing =
      for dir <- Path.wildcard(Path.join([root, "packages", "*"])), do: Path.basename(dir)

    for dep <- deps do
      cond do
        dep == name ->
          raise Mix.Error, message: "#{name} cannot depend on itself"

        dep not in existing ->
          raise Mix.Error, message: "dependency #{dep} has no directory under packages/"

        not Map.has_key?(registry, String.to_atom(dep)) ->
          raise Mix.Error, message: "dependency #{dep} is not listed in packages.exs"

        true ->
          :ok
      end
    end
  end

  # Adds the entry (sorted) or checks the existing entry already allows `deps`.
  defp register!(root, registry, name, deps, dev_only?) do
    atom = String.to_atom(name)

    case Map.fetch(registry, atom) do
      {:ok, entry} ->
        if entry.dev_only != dev_only?,
          do:
            raise(Mix.Error,
              message:
                "packages.exs lists #{name} with dev_only: #{entry.dev_only}; fix the flag or the entry"
            )

        allowed = Packages.allowed(registry, atom)
        transitional = Enum.map(entry.transitional, &elem(&1, 0))

        case Enum.reject(
               deps,
               &(String.to_atom(&1) in allowed or String.to_atom(&1) in transitional)
             ) do
          [] ->
            :ok

          bad ->
            raise Mix.Error,
              message:
                "packages.exs does not allow #{name} to depend on #{Enum.join(bad, ", ")}. " <>
                  "Edit its entry (a transitional edge needs a removal node) and retry."
        end

      :error ->
        insert_entry!(root, name, deps, dev_only?)
    end
  end

  defp insert_entry!(root, name, deps, dev_only?) do
    file = Packages.load_registry(root) && Orbital.Workspace.Repo.packages_file(root)
    lines = file |> File.read!() |> String.split("\n")

    options =
      if(dev_only?, do: "dev_only: true, ", else: "") <>
        "deps: [#{Enum.map_join(deps, ", ", &":#{&1}")}]"

    entry = "  {:#{name}, #{options}},"

    index =
      Enum.find_index(lines, fn line ->
        case Regex.run(~r/^  \{:([a-z0-9_]+),/, line) do
          [_, other] -> other > name
          nil -> false
        end
      end) || Enum.find_index(lines, &(&1 == "]")) ||
        raise Mix.Error, message: "cannot find the end of packages.exs"

    lines = List.insert_at(lines, index, entry)
    File.write!(file, Enum.join(lines, "\n"))
    Packages.load_registry(root)
    :ok
  end

  defp mix_exs(name, deps, dev_only?) do
    module = Macro.camelize(name)

    dep_lines =
      Enum.map(deps, &~s(      {:#{&1}, path: "../#{&1}"})) ++ [@tools_dep]

    tags = if dev_only?, do: "[:library, :dev_only]", else: "[:library]"

    """
    defmodule #{module}.MixProject do
      use Mix.Project

      def project do
        [
          app: :#{name},
          version: "0.1.0",
          workspace: [tags: #{tags}],
          elixir: "~> 1.19",
          elixirc_paths: elixirc_paths(Mix.env()),
          aliases: [
            "test.fast": ["test --exclude exhaustive --exclude integration"],
            precommit: ["cmd ../../tools/gate #{name}"]
          ],
          start_permanent: Mix.env() == :prod,
          deps: deps()
        ]
      end

      def application do
        [extra_applications: [:logger]]
      end

      def cli do
        [preferred_envs: ["test.fast": :test]]
      end

      defp deps do
        [
    #{Enum.join(dep_lines, ",\n")}
        ]
      end

      defp elixirc_paths(:test), do: ["lib", "test/support"]
      defp elixirc_paths(_env), do: ["lib"]
    end
    """
  end

  defp formatter do
    """
    [
      inputs: ["{mix,.formatter}.exs", "{config,lib,test}/**/*.{ex,exs}"]
    ]
    """
  end

  defp layers(name, module_path) do
    """
    # Library layering, bottom to top. A file may depend only on files in its own
    # layer or a lower one. Checked by `mix orbital.layers` (part of tools/gate).
    [
      {:#{String.replace_prefix(name, "orbital_", "")}, [paths: ["#{module_path}"]]}
    ]
    """
  end

  defp root_module(name, namespace) do
    """
    defmodule #{namespace} do
      @moduledoc \"\"\"
      The `#{name}` package: TODO describe what this package owns.

      Everything in this package lives in the `#{namespace}` namespace.
      \"\"\"
    end
    """
  end

  defp readme(name, namespace, deps, dev_only?) do
    """
    # #{name}

    Namespace `#{namespace}`.#{if dev_only?, do: " Dev/test only: depend on it with `only: [:dev, :test]`.", else: ""}

    Depends on: #{if deps == [], do: "nothing in the workspace", else: Enum.join(deps, ", ")}.

    ```sh
    tools/gate #{name}
    cd packages/#{name} && mix test.fast
    ```
    """
  end
end
