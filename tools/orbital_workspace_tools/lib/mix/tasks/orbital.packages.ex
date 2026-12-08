defmodule Mix.Tasks.Orbital.Packages do
  use Mix.Task

  alias Orbital.Workspace.{Packages, Repo}

  @shortdoc "Checks package dependencies against packages.exs"

  @moduledoc """
  Checks the path dependencies between workspace packages against `packages.exs`.

      mix orbital.packages
      mix orbital.packages --strict
      mix orbital.packages --graph
      mix orbital.packages --graph --focus orbital_review --format dot
      mix orbital.packages --root PATH

  The check reads every `mix.exs` below `packages/` and `apps/`, and fails when

    * a package depends on a package its `packages.exs` entry does not allow
      (directly, or through the transitive closure of its `deps`; `transitional` entries
      allow single extra edges);
    * a package depends on a dev-only package without `only: [:dev, :test]`;
    * the dependency graph has a cycle.

  It warns about packages (or dependencies) that `packages.exs` does not list, and about
  transitional entries that are no longer used. Packages listed in `packages.exs` that have no
  directory yet are planned and ignored.

  Options:

    * `--strict` also fails while any `legacy` or `transitional` entry remains and turns the
      warnings into errors. This is the end-state check.
    * `--graph` prints the actual dependency graph (every package and application, from the
      path dependencies in each `mix.exs`) and exits. Dashed arrows are dev/test-only or
      transitional edges, double boxes are legacy packages. This replaces `mix workspace.graph`.
    * `--format mermaid|dot|text` with `--graph`: a mermaid flowchart (default), Graphviz DOT,
      or one `project: dependencies` line per project.
    * `--focus A,B` with `--graph`: only the named projects, what they depend on and what
      depends on them. Names may omit the `orbital_` prefix.
    * `--root PATH` uses PATH as the workspace root instead of searching upwards for
      `packages.exs`.

  Works from any directory of the workspace.
  """

  @impl Mix.Task
  def run(args) do
    {opts, _rest} =
      OptionParser.parse!(args,
        strict: [
          strict: :boolean,
          graph: :boolean,
          root: :string,
          format: :string,
          focus: :string
        ]
      )

    root = Keyword.get_lazy(opts, :root, fn -> Repo.root!() end) |> Path.expand()
    registry = Packages.load_registry(root)
    discovered = Packages.discover(root)

    if opts[:graph] do
      discovered =
        case opts[:focus] do
          nil -> discovered
          focus -> Packages.focus(discovered, String.split(focus, ",", trim: true))
        end

      graph =
        case Keyword.get(opts, :format, "mermaid") do
          "mermaid" -> Packages.mermaid(registry, discovered)
          "dot" -> Packages.dot(registry, discovered)
          "text" -> Packages.text(discovered)
          other -> Mix.raise("unknown --format #{inspect(other)} (mermaid, dot or text)")
        end

      Mix.shell().info(String.trim_trailing(graph))
    else
      result = Packages.check(registry, discovered, strict: opts[:strict] || false)
      Enum.each(result.warnings, &Mix.shell().info("warning: #{&1}"))

      case result.errors do
        [] ->
          Mix.shell().info(
            "Packages OK: #{map_size(discovered)} projects, " <>
              "#{discovered |> Enum.map(fn {_n, i} -> length(i.edges) end) |> Enum.sum()} dependencies"
          )

        errors ->
          Enum.each(errors, fn error -> Mix.shell().error(error) end)
          Mix.raise("Package check failed with #{length(errors)} problem(s)")
      end
    end
  end
end
