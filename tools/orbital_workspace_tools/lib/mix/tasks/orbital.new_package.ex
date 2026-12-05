defmodule Mix.Tasks.Orbital.NewPackage do
  use Mix.Task

  alias Orbital.Workspace.{NewPackage, Repo}

  @shortdoc "Generates a workspace package and registers it in packages.exs"

  @moduledoc """
  Generates a new package under `packages/`.

      mix orbital.new_package orbital_contacts --deps orbital_resources
      mix orbital.new_package orbital_evidence --deps orbital_dynamics --dev-only

  Options:

    * `--deps a,b` comma-separated workspace packages the new package depends on (each must
      exist under `packages/` and be listed in `packages.exs`)
    * `--dev-only` the package is dev/test-only (`only: [:dev, :test]` for its consumers)
    * `--root PATH` the workspace root (default: found from the current directory)

  Generated: `mix.exs` (elixir ~> 1.19, path deps, the `orbital_workspace_tools` dev/test
  dependency, workspace tags, a `precommit` alias that calls `tools/gate`, and `test.fast`),
  `lib/orbital/<name>.ex` with a moduledoc, `layers.exs` with one layer, `.formatter.exs`,
  `test/test_helper.exs` and `README.md`.

  `packages.exs` is updated too. If it already lists the package (the planned packages are
  pre-registered) the requested deps must be allowed by that entry; otherwise a new entry is
  inserted in sorted position.

  Afterwards run `HEX_OFFLINE=1 mix deps.get` in the new package (add `--no-offline` knowledge
  as needed) and `tools/gate <name>`.
  """

  @impl Mix.Task
  def run(args) do
    {opts, names} =
      OptionParser.parse!(args, strict: [deps: :string, dev_only: :boolean, root: :string])

    name =
      case names do
        [name] -> name
        _other -> Mix.raise("usage: mix orbital.new_package NAME --deps a,b [--dev-only]")
      end

    root = Keyword.get_lazy(opts, :root, fn -> Repo.root!() end) |> Path.expand()
    deps = (opts[:deps] || "") |> String.split(",", trim: true)

    created = NewPackage.create(root, name, deps: deps, dev_only: opts[:dev_only] || false)
    Enum.each(created, &Mix.shell().info("* created #{&1}"))
    Mix.shell().info("* registered #{name} in packages.exs")
  end
end
