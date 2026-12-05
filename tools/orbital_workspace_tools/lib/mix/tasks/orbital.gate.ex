defmodule Mix.Tasks.Orbital.Gate do
  use Mix.Task

  alias Orbital.Workspace.{Gate, Repo}

  @shortdoc "Runs the compile, format, test-compile and layers gate for packages"

  @moduledoc """
  The gate every refactor node must pass. Normally run through `tools/gate`, which works from
  any directory of the workspace.

      tools/gate orbital_foundation
      tools/gate orbital_foundation orbital_planning
      tools/gate --no-dependents orbital_planning
      tools/gate --dry-run orbital_foundation

  For each selected package, in dependency order, it runs

    1. `mix compile --force --warnings-as-errors`
    2. `mix format --check-formatted`
    3. `mix test --exclude test --warnings-as-errors` (compiles every test file, runs none)
    4. `mix orbital.layers`

  and then `mix orbital.packages` for the workspace. The selection is the named packages plus
  every package that depends on them (found from the path dependencies in each `mix.exs`);
  `apps/orbital_workbench` is always excluded. The run stops at the first failing step, prints
  a PASS/FAIL summary and exits non-zero.

  Options:

    * `--no-dependents` gate only the named packages
    * `--dry-run` print the plan and run nothing
    * `--root PATH` the workspace root (default: found from the current directory)

  Package names may omit the `orbital_` prefix.
  """

  @impl Mix.Task
  def run(args) do
    {opts, names} =
      OptionParser.parse!(args,
        strict: [dependents: :boolean, dry_run: :boolean, root: :string]
      )

    if names == [], do: Mix.raise("usage: tools/gate [--no-dependents] [--dry-run] PACKAGE...")

    root = Keyword.get_lazy(opts, :root, fn -> Repo.root!() end) |> Path.expand()
    discovered = Gate.discover(root)
    selected = Gate.select(discovered, names, dependents: Keyword.get(opts, :dependents, true))
    steps = Gate.plan(root, discovered, selected)

    Mix.shell().info("Gate packages (dependency order): #{Enum.join(selected, ", ")}")

    if opts[:dry_run] do
      Enum.each(steps, fn step ->
        Mix.shell().info("  #{step.label}: mix #{Enum.join(step.args, " ")}")
      end)
    else
      {outcome, results} = Gate.run(steps)
      Mix.shell().info(Gate.summary(outcome, results, steps))

      if outcome == :error, do: exit({:shutdown, 1})
    end
  end
end
