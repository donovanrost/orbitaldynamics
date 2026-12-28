defmodule Mix.Tasks.Orbital.Gate do
  use Mix.Task

  alias Orbital.Workspace.{Gate, Repo, TestPlan}

  @shortdoc "Runs the compile, format, test-compile and layers gate for packages"

  @moduledoc """
  The per-package gate. Normally run through `tools/gate`, which works from
  any directory of the workspace.

      tools/gate orbital_foundation
      tools/gate orbital_foundation orbital_planning
      tools/gate --no-dependents orbital_planning
      tools/gate --dry-run orbital_foundation
      tools/gate --affected                      # packages changed since the merge-base with main
      tools/gate --affected --base origin/main   # ... with another ref

  The portable workspace runs rustfmt, Clippy and rustdoc when selected.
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

    * `--no-dependents` gate only the named (or changed) packages
    * `--affected` gate the packages affected by the files changed since the merge-base with
      `--base` (committed, staged, unstaged and untracked files), instead of naming packages.
      It uses the selection of `tools/test` (`mix help orbital.test`), so gate and test agree;
      applications and the tools project are not part of the gate. Nothing selected means
      nothing to gate, which passes.
    * `--base REF` the ref for `--affected` (default `main`)
    * `--dry-run` print the plan and run nothing
    * `--root PATH` the workspace root (default: found from the current directory)

  Package names may omit the `orbital_` prefix.
  """

  @impl Mix.Task
  def run(args) do
    {opts, names} =
      OptionParser.parse!(args,
        strict: [
          dependents: :boolean,
          dry_run: :boolean,
          root: :string,
          affected: :boolean,
          base: :string
        ]
      )

    if Keyword.get(opts, :affected, false) and names != [],
      do: Mix.raise("name packages or pass --affected, not both")

    if names == [] and not Keyword.get(opts, :affected, false),
      do: Mix.raise("usage: tools/gate [--no-dependents] [--dry-run] [--affected] PACKAGE...")

    root = Keyword.get_lazy(opts, :root, fn -> Repo.root!() end) |> Path.expand()
    discovered = Gate.discover(root)
    dependents = Keyword.get(opts, :dependents, true)

    {selected, cargo?} =
      if opts[:affected] do
        changes = TestPlan.changed_files(root, Keyword.get(opts, :base, "main"))
        Orbital.Workspace.SchemaGate.run!(root, changes, opts[:dry_run])

        Mix.shell().info(
          "Affected: #{length(changes.files)} file(s) changed since " <>
            "#{String.slice(changes.merge_base, 0, 9)} (merge-base with #{changes.base}), plus working tree"
        )

        selection =
          TestPlan.select(root, discovered, {:files, changes.files}, dependents: dependents)

        {for(%{kind: :package, name: name} <- selection.entries, do: name),
         Enum.any?(selection.entries, &(&1.kind == :cargo))}
      else
        named = Gate.select(discovered, names, dependents: false)

        {Gate.select(discovered, named, dependents: dependents),
         Enum.any?(named, &(&1 in Map.values(TestPlan.cargo_members())))}
      end

    steps = Gate.plan(root, discovered, selected, cargo: cargo?)

    Mix.shell().info("Gate packages (dependency order): #{Enum.join(selected, ", ")}")

    if opts[:dry_run] do
      Enum.each(steps, fn step ->
        Mix.shell().info("  #{step.label}: #{step.cmd} #{Enum.join(step.args, " ")}")
      end)
    else
      Orbital.Workspace.IdentityAudit.check!(root)
      {outcome, results} = Gate.run(steps)
      Mix.shell().info(Gate.summary(outcome, results, steps))

      if outcome == :error, do: exit({:shutdown, 1})
    end
  end
end
