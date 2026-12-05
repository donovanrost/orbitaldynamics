defmodule Mix.Tasks.Orbital.Rename do
  use Mix.Task

  alias Orbital.Workspace.{Rename, Repo}

  @shortdoc "Renames module namespaces and moves their files"

  @moduledoc """
  Applies module renames across the workspace.

      mix orbital.rename --map refactor/renames/orbital_events.exs
      mix orbital.rename --map a.exs --map b.exs --dry-run
      mix orbital.rename --map a.exs --scan packages/orbital_foundation --root /path/to/repo

  Each map file evaluates to a list of `{"Old.Prefix", "New.Prefix"}` tuples:

      [
        {"OrbitalDynamics.Events", "Orbital.Events"},
        {"OrbitalDynamics.EventSearch", "Orbital.Events.Search"}
      ]

  A mapping renames the module with that exact name and every module beneath it, by whole
  name segments only: `OrbitalDynamics.Foo` never touches `OrbitalDynamics.FooBar`. The longest
  matching prefix wins and a name is renamed once (mappings do not chain).

  Rewritten: `defmodule` lines, every alias form (`alias A.B`, `alias A.B, as: C`,
  `alias A.{B, C.D}`), fully qualified references (calls, `%Mod{}` structs, `&Mod.fun/1`,
  typespecs), `@behaviour`, `use`, `import`, `require`, short references through an alias when
  they are renamed differently from the alias, and module names in comments, `@moduledoc`/`@doc`
  strings and Markdown. Alias statements get `, as: OldName` when a rename changes the last
  name segment, so short references keep working.

  Not rewritten but listed: string literals equal to (or containing) a renamed module name, in
  Elixir and JSON files. Review them by hand; artifact content must not contain module names
  at all (see `refactor/PLAN.md`).

  Files move to match their new module: `lib/orbital_dynamics/events/x.ex` defining
  `OrbitalDynamics.Events.X` becomes `lib/orbital/events/x.ex` (and the same for `test/`),
  within the same package. Files whose path did not follow their module name are rewritten in
  place and listed as kept. A move that would overwrite a file aborts the whole run before
  anything is written.

  Options:

    * `--map FILE` a map file; repeatable, merged (conflicting mappings are an error)
    * `--dry-run` plan and print the summary, change nothing
    * `--scan DIR` directory to scan; repeatable (default: `packages`, `apps` and `tools` below
      the root). `deps`, `_build`, `node_modules`, `.git` and `tmp` are skipped.
    * `--root PATH` the workspace root (default: found from the current directory)
    * `--verbose` list every flagged string, warning and kept file (default: the first 25)

  Run `mix format` in the affected packages afterwards; alias lines are not reflowed. Layer
  files (`layers.exs`) and `priv` data are not renamed except as described above.
  Alias tracking is per file and sequential, so verify with `tools/gate <package>`.
  """

  @impl Mix.Task
  def run(args) do
    {opts, _rest} =
      OptionParser.parse!(args,
        strict: [map: :keep, dry_run: :boolean, scan: :keep, root: :string, verbose: :boolean]
      )

    root = Keyword.get_lazy(opts, :root, fn -> Repo.root!() end) |> Path.expand()
    map_files = opts |> Keyword.get_values(:map)
    entries = Rename.load_maps(map_files)

    dirs =
      case Keyword.get_values(opts, :scan) do
        [] -> Enum.map(~w(packages apps tools), &Path.join(root, &1))
        scan -> Enum.map(scan, &Path.expand/1)
      end

    plan = Rename.plan(dirs, entries, exclude: map_files)

    if plan.errors != [] do
      Enum.each(plan.errors, fn error -> Mix.shell().error(error) end)

      Mix.raise(
        "Rename aborted: #{length(plan.errors)} file move problem(s); nothing was written"
      )
    end

    report(plan, root, opts)

    if opts[:dry_run] do
      Mix.shell().info("Dry run: nothing was written.")
    else
      Rename.apply_plan(plan)

      Mix.shell().info(
        "Rename applied. Run mix format in the affected packages, then tools/gate."
      )
    end
  end

  defp report(plan, root, opts) do
    limit = if opts[:verbose], do: :infinity, else: 25
    shell = Mix.shell()
    counts = Rename.counts(plan)

    for {title, lines} <- [
          {"Strings to review (not rewritten)",
           for(
             f <- plan.files,
             s <- f.result.strings,
             do: "#{rel(f.path, root)}:#{s.line} [#{s.kind}] #{s.text}"
           )},
          {"Warnings",
           for(f <- plan.files, w <- f.result.warnings, do: "#{rel(f.path, root)}: #{w}")},
          {"Files kept in place",
           for(f <- plan.files, f.kept, do: "#{rel(f.path, root)} (#{f.kept})")}
        ],
        lines != [] do
      shell.info("\n#{title}: #{length(lines)}")
      lines |> take(limit) |> Enum.each(fn line -> shell.info("  #{line}") end)

      if limit != :infinity and length(lines) > limit,
        do: shell.info("  ... (--verbose lists all)")
    end

    moves =
      for f <- plan.files, f.new_path, do: "#{rel(f.path, root)} -> #{rel(f.new_path, root)}"

    if moves != [] do
      shell.info("\nFile moves: #{length(moves)}")
      moves |> take(limit) |> Enum.each(fn line -> shell.info("  #{line}") end)

      if limit != :infinity and length(moves) > limit,
        do: shell.info("  ... (--verbose lists all)")
    end

    shell.info("""

    Summary:
      files rewritten:   #{counts.files_changed}
      files moved:       #{counts.files_moved}
      modules renamed:   #{counts.modules_renamed}
      references:        #{counts.references}
      aliases changed:   #{counts.aliases}
      strings to review: #{counts.strings_listed}
      warnings:          #{counts.warnings}
      kept in place:     #{counts.kept}\
    """)
  end

  defp take(list, :infinity), do: list
  defp take(list, n), do: Enum.take(list, n)

  defp rel(path, root), do: Path.relative_to(path, root)
end
