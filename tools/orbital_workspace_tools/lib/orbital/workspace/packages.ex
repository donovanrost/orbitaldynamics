defmodule Orbital.Workspace.Packages do
  @moduledoc """
  The package registry (`packages.exs`) and the dependency check behind `mix orbital.packages`.

  ## `packages.exs`

  The file evaluates to a list of `{package, options}` tuples, one per line, sorted by name:

      [
        {:orbital_artifact, deps: []},
        {:orbital_lineage, deps: [:orbital_artifact]},
        {:orbital_planning, legacy: true, deps: []},
        {:orbital_studies, deps: [:orbital_events], transitional: [{:orbital_planning, "removed when the planning split lands"}]}
      ]

  Options:

    * `deps:` the packages this one may depend on. A direct dependency must lie within the
      transitive closure of this list. `:runtime` means every non-dev-only package and
      `:any` means every package.
    * `legacy: true` marks a package of the pre-decomposition layout. A legacy package may
      depend on its listed deps and on any non-legacy runtime package.
    * `transitional: [{dep, reason}]` allows one temporary extra edge.
    * `dev_only: true` marks a dev/test-only package. Other packages may depend on it only with
      `only: [:dev, :test]` (or `:dev`, or `:test`).
    * `app: true` marks an application, which is never a dependency of a package.

  Packages listed here without a directory are planned and are ignored by the check.
  """

  @type entry :: %{
          name: atom(),
          deps: [atom()] | :runtime | :any,
          legacy: boolean(),
          dev_only: boolean(),
          app: boolean(),
          transitional: [{atom(), String.t()}]
        }

  @type edge :: %{to: atom(), only: String.t() | nil}

  @type result :: %{errors: [String.t()], warnings: [String.t()]}

  alias Orbital.Workspace.Repo

  @doc "Reads and normalises `packages.exs`. Returns a map of name to entry."
  @spec load_registry(Path.t()) :: %{atom() => entry()}
  def load_registry(root) do
    file = Repo.packages_file(root)

    unless File.regular?(file), do: raise(Mix.Error, message: "#{file} does not exist")

    {list, _binding} = Code.eval_file(file)
    parse_registry(list, file)
  end

  @doc false
  @spec parse_registry(term(), String.t()) :: %{atom() => entry()}
  def parse_registry(list, source \\ "packages.exs")

  def parse_registry(list, source) when is_list(list) do
    Enum.reduce(list, %{}, fn
      {name, opts}, acc when is_atom(name) and is_list(opts) ->
        if Map.has_key?(acc, name),
          do: raise(Mix.Error, message: "#{source}: duplicate entry #{inspect(name)}")

        Map.put(acc, name, normalise(name, opts, source))

      other, _acc ->
        raise Mix.Error,
          message: "#{source}: expected {package, options}, got #{inspect(other)}"
    end)
  end

  def parse_registry(_other, source),
    do: raise(Mix.Error, message: "#{source}: expected a list of {package, options} tuples")

  defp normalise(name, opts, source) do
    known = [:deps, :legacy, :transitional, :dev_only, :app]

    case Keyword.keys(opts) -- known do
      [] ->
        :ok

      unknown ->
        raise Mix.Error, message: "#{source}: #{name} has unknown options #{inspect(unknown)}"
    end

    deps = Keyword.get(opts, :deps, [])

    unless deps in [:runtime, :any] or is_list(deps),
      do: raise(Mix.Error, message: "#{source}: #{name} has invalid deps #{inspect(deps)}")

    %{
      name: name,
      deps: deps,
      legacy: Keyword.get(opts, :legacy, false),
      dev_only: Keyword.get(opts, :dev_only, false),
      app: Keyword.get(opts, :app, false),
      transitional: Keyword.get(opts, :transitional, [])
    }
  end

  @doc """
  Reads every project's `mix.exs` and returns `%{name => %{dir, kind, edges}}`.

  An edge is a path dependency on another project below `packages/` or `apps/`. Path
  dependencies elsewhere (the tools project, for instance) are ignored.
  """
  @spec discover(Path.t()) :: %{atom() => %{dir: Path.t(), kind: atom(), edges: [edge()]}}
  def discover(root) do
    projects = Repo.projects(root)
    names = MapSet.new(projects, & &1.name)

    Map.new(projects, fn %{name: name, dir: dir, kind: kind} ->
      edges =
        dir
        |> Path.join("mix.exs")
        |> File.read!()
        |> parse_path_deps()
        |> Enum.filter(fn {dep, path, _only} ->
          MapSet.member?(names, dep) and project_path?(Path.expand(path, dir), root)
        end)
        |> Enum.map(fn {dep, _path, only} -> %{to: dep, only: only} end)
        |> Enum.uniq()
        |> Enum.sort_by(& &1.to)

      {name, %{dir: dir, kind: kind, edges: edges}}
    end)
  end

  defp project_path?(path, root) do
    String.starts_with?(path, Path.join(root, "packages") <> "/") or
      String.starts_with?(path, Path.join(root, "apps") <> "/")
  end

  @doc """
  Extracts `{dep, path, only}` for each path dependency tuple in the text of a `mix.exs`.

  `only` is the source text of the `only:` option, or nil.
  """
  @spec parse_path_deps(String.t()) :: [{atom(), String.t(), String.t() | nil}]
  def parse_path_deps(text) do
    text = Regex.replace(~r/#[^\n]*/, text, "")

    ~r/\{\s*:([a-z_][a-zA-Z0-9_]*)\s*,([^{}]*)\}/s
    |> Regex.scan(text)
    |> Enum.flat_map(fn [_all, name, rest] ->
      case Regex.run(~r/\bpath:\s*"([^"]+)"/, rest) do
        [_, path] ->
          only =
            case Regex.run(~r/\bonly:\s*(\[[^\]]*\]|:[a-z_]+)/, rest) do
              [_, only] -> only
              nil -> nil
            end

          [{String.to_atom(name), path, only}]

        nil ->
          []
      end
    end)
  end

  @doc """
  Checks the discovered packages against the registry.

  Options: `strict: true` additionally fails on legacy and transitional entries and on
  packages or dependencies missing from the registry.
  """
  @spec check(%{atom() => entry()}, map(), keyword()) :: result()
  def check(registry, discovered, opts \\ []) do
    strict? = Keyword.get(opts, :strict, false)
    allowed = Map.new(registry, fn {name, _entry} -> {name, allowed(registry, name)} end)

    {errors, warnings} =
      discovered
      |> Enum.sort_by(&elem(&1, 0))
      |> Enum.reduce({[], []}, fn {name, info}, {errors, warnings} ->
        case Map.fetch(registry, name) do
          :error ->
            {errors, ["#{name} is not listed in packages.exs" | warnings]}

          {:ok, entry} ->
            Enum.reduce(info.edges, {errors, warnings}, fn edge, {errors, warnings} ->
              edge_problem(entry, edge, registry, allowed, {errors, warnings})
            end)
        end
      end)

    cycles =
      for cycle <- cycles(discovered), do: "dependency cycle among: #{Enum.join(cycle, ", ")}"

    stale = stale_transitionals(registry, discovered)

    problems = errors ++ cycles ++ if(strict?, do: strict_errors(registry, discovered), else: [])
    notes = warnings ++ stale

    if strict? do
      %{errors: Enum.sort(problems ++ notes), warnings: []}
    else
      %{errors: Enum.sort(problems), warnings: Enum.sort(notes)}
    end
  end

  defp edge_problem(entry, edge, registry, allowed, {errors, warnings}) do
    case Map.fetch(registry, edge.to) do
      :error ->
        {errors,
         ["#{entry.name} depends on #{edge.to}, which is not listed in packages.exs" | warnings]}

      {:ok, target} ->
        cond do
          target.dev_only and not entry.dev_only and is_nil(edge.only) ->
            {[
               "#{entry.name} depends on dev-only package #{edge.to} without only: [:dev, :test]"
               | errors
             ], warnings}

          target.dev_only and not is_nil(edge.only) ->
            {errors, warnings}

          MapSet.member?(allowed[entry.name], edge.to) ->
            {errors, warnings}

          Enum.any?(entry.transitional, fn {dep, _reason} -> dep == edge.to end) ->
            {errors, warnings}

          true ->
            {[
               "#{entry.name} may not depend on #{edge.to} (allowed: #{allowed_list(allowed[entry.name])})"
               | errors
             ], warnings}
        end
    end
  end

  defp allowed_list(set) do
    case MapSet.to_list(set) do
      [] -> "none"
      list -> list |> Enum.sort() |> Enum.join(", ")
    end
  end

  defp strict_errors(registry, discovered) do
    legacy = for {name, %{legacy: true}} <- registry, do: "legacy entry #{name} remains"

    transitional =
      for {name, entry} <- registry,
          {dep, reason} <- entry.transitional,
          do: "transitional edge #{name} -> #{dep} remains (#{reason})"

    unlisted =
      for {name, _info} <- Enum.sort_by(discovered, &elem(&1, 0)),
          not Map.has_key?(registry, name),
          do: "#{name} is not listed in packages.exs"

    legacy ++ transitional ++ unlisted
  end

  defp stale_transitionals(registry, discovered) do
    for {name, entry} <- registry,
        info = discovered[name],
        {dep, reason} <- entry.transitional,
        not Enum.any?(info.edges, &(&1.to == dep)),
        do: "transitional edge #{name} -> #{dep} is unused; delete it (#{reason})"
  end

  @doc """
  The set of packages `name` may depend on directly: the transitive closure of its `deps`
  (all non-legacy runtime packages too, for a legacy package).
  """
  @spec allowed(%{atom() => entry()}, atom()) :: MapSet.t(atom())
  def allowed(registry, name) do
    entry = Map.fetch!(registry, name)
    closure = closure(registry, expand(entry.deps, registry), MapSet.new())

    if entry.legacy do
      extra =
        for {other, e} <- registry, not e.legacy, not e.dev_only, not e.app, do: other

      MapSet.union(closure, MapSet.new(extra))
    else
      closure
    end
    |> MapSet.delete(name)
  end

  defp expand(:any, registry), do: Map.keys(registry)

  defp expand(:runtime, registry),
    do: for({name, e} <- registry, not e.dev_only and not e.app, do: name)

  defp expand(list, _registry), do: list

  defp closure(_registry, [], seen), do: seen

  defp closure(registry, [name | rest], seen) do
    if MapSet.member?(seen, name) do
      closure(registry, rest, seen)
    else
      next =
        case Map.fetch(registry, name) do
          {:ok, entry} -> expand(entry.deps, registry)
          :error -> []
        end

      closure(registry, next ++ rest, MapSet.put(seen, name))
    end
  end

  @doc """
  Returns the dependency cycles as sorted lists of the packages that depend on each other
  (strongly connected components with more than one member, or a self dependency).
  """
  @spec cycles(map()) :: [[atom()]]
  def cycles(discovered) do
    graph = Map.new(discovered, fn {name, info} -> {name, Enum.map(info.edges, & &1.to)} end)
    reach = Map.new(graph, fn {name, _} -> {name, reachable(graph, name)} end)

    graph
    |> Map.keys()
    |> Enum.map(fn name ->
      [
        name
        | for(
            other <- Map.keys(graph),
            other != name,
            name in reach[other] and other in reach[name],
            do: other
          )
      ]
      |> Enum.sort()
    end)
    |> Enum.filter(fn
      [only] -> only in reach[only]
      _members -> true
    end)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp reachable(graph, start), do: reachable(graph, Map.get(graph, start, []), MapSet.new())

  defp reachable(_graph, [], seen), do: seen

  defp reachable(graph, [next | rest], seen) do
    if MapSet.member?(seen, next),
      do: reachable(graph, rest, seen),
      else: reachable(graph, Map.get(graph, next, []) ++ rest, MapSet.put(seen, next))
  end

  @doc "Renders the dependency graph as a mermaid flowchart."
  @spec mermaid(%{atom() => entry()}, map()) :: String.t()
  def mermaid(registry, discovered) do
    nodes =
      for {name, info} <- Enum.sort_by(discovered, &elem(&1, 0)) do
        entry = registry[name]

        {open, close} =
          cond do
            info.kind == :app -> {"([", "])"}
            entry && entry.dev_only -> {"{{", "}}"}
            entry && entry.legacy -> {"[[", "]]"}
            true -> {"[", "]"}
          end

        "  #{name}#{open}#{name}#{close}"
      end

    edges =
      for {name, info} <- Enum.sort_by(discovered, &elem(&1, 0)),
          edge <- info.edges do
        transitional? =
          case registry[name] do
            nil -> false
            entry -> Enum.any?(entry.transitional, fn {dep, _} -> dep == edge.to end)
          end

        arrow =
          cond do
            edge.only -> "-.->"
            transitional? -> "-.->"
            true -> "-->"
          end

        "  #{name} #{arrow} #{edge.to}"
      end

    Enum.join(["graph TD" | nodes ++ edges], "\n") <> "\n"
  end

  @doc """
  Keeps the projects named in `focus` (with or without the `orbital_` prefix), everything they
  depend on and everything that depends on them, and the edges among those.
  """
  @spec focus(map(), [String.t()]) :: map()
  def focus(discovered, focus) do
    graph = Map.new(discovered, fn {name, info} -> {name, Enum.map(info.edges, & &1.to)} end)

    reverse =
      Enum.reduce(graph, %{}, fn {name, deps}, acc ->
        Enum.reduce(deps, acc, fn dep, acc -> Map.update(acc, dep, [name], &[name | &1]) end)
      end)

    roots =
      for name <- focus do
        Enum.find(Map.keys(discovered), &(Atom.to_string(&1) in [name, "orbital_" <> name])) ||
          raise Mix.Error, message: "unknown project #{inspect(name)} in --focus"
      end

    keep =
      Enum.reduce(roots, MapSet.new(roots), fn root, keep ->
        keep
        |> MapSet.union(reachable(graph, root))
        |> MapSet.union(reachable(reverse, root))
      end)

    for {name, info} <- discovered, name in keep, into: %{} do
      {name, %{info | edges: Enum.filter(info.edges, &(&1.to in keep))}}
    end
  end

  @doc "Renders the dependency graph as Graphviz DOT (same edge and node styles as `mermaid/2`)."
  @spec dot(%{atom() => entry()}, map()) :: String.t()
  def dot(registry, discovered) do
    nodes =
      for {name, info} <- Enum.sort_by(discovered, &elem(&1, 0)) do
        entry = registry[name]

        shape =
          cond do
            info.kind == :app -> "ellipse"
            entry && entry.dev_only -> "hexagon"
            entry && entry.legacy -> "box3d"
            true -> "box"
          end

        "  #{name} [shape=#{shape}];"
      end

    edges =
      for {name, info} <- Enum.sort_by(discovered, &elem(&1, 0)), edge <- info.edges do
        style = if dashed?(registry, name, edge), do: " [style=dashed]", else: ""
        "  #{name} -> #{edge.to}#{style};"
      end

    Enum.join(["digraph orbital {" | nodes ++ edges] ++ ["}"], "\n") <> "\n"
  end

  @doc "Renders the dependency graph as text: one line per project with its dependencies."
  @spec text(map()) :: String.t()
  def text(discovered) do
    for {name, info} <- Enum.sort_by(discovered, &elem(&1, 0)), into: "" do
      deps = Enum.map_join(info.edges, ", ", & &1.to)
      "#{name}: #{if deps == "", do: "-", else: deps}\n"
    end
  end

  defp dashed?(registry, name, edge) do
    transitional? =
      case registry[name] do
        nil -> false
        entry -> Enum.any?(entry.transitional, fn {dep, _} -> dep == edge.to end)
      end

    edge.only != nil or transitional?
  end
end
