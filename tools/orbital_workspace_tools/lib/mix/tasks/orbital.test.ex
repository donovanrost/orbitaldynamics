defmodule Mix.Tasks.Orbital.Test do
  use Mix.Task

  alias Orbital.Workspace.{Gate, Repo, TestPlan, TestRunner}

  @shortdoc "Runs Mix and Cargo tests only in the projects a change affects"

  @moduledoc """
  Runs the tests relevant to a change, with one command. Normally run through `tools/test`,
  which works from any directory of the workspace.

      tools/test                         # files changed since the merge-base with main
      tools/test --dry-run               # print the selection and why, run nothing
      tools/test --only-changed          # skip the packages that merely depend on a change
      tools/test orbital_foundation      # named packages (plus dependents) instead of the diff
      tools/test --base origin/main      # diff against another ref
      tools/test --all                   # every package, the workbench and the tools
      tools/test --jobs 4                # four packages at once (default 2)
      tools/test -- --failed             # arguments after `--` go to `mix test`
      tools/test --all -- --include integration

  ## Selection

  By default the changed files are those that differ from the merge-base of `--base`
  (default `main`, else `origin/main`) and the working tree: committed, staged, unstaged and
  untracked files. Naming packages replaces the diff; `--all` selects everything.

  Files map to projects as follows (the first rule that matches wins):

    * Cargo member changes select Cargo and downstream Mix entry points and adapters.
      Manifests, locks and member library roots also select the tools audit.
      Naming a member owner includes Cargo. The shared NIF helper selects Mix and optional build script callers;
    * workspace-wide files (`packages.exs`, `.tool-versions`, `.formatter.exs` and `mix.lock`
      at the root, `tools/gate`, `tools/test`) select everything;
    * `*.md` files select nothing, except the ones a test reads: the `orbital_dynamics`
      README and `docs/` (the explicit list is `Orbital.Workspace.TestPlan.doc_readers/0`);
    * `packages/orbital_fixtures/<dir>/**` selects `orbital_fixtures` and every package with
      a symlink named `<dir>` into it (`studies`, `study_results`, `schemas`; the links are
      detected, not listed);
    * `packages/<pkg>/**` selects `<pkg>`, `apps/<app>/**` selects the application and
      `tools/orbital_workspace_tools/**` selects the tools project's own tests;
    * `tools/test_support/**` selects projects whose `test/test_helper.exs` loads that file;
    * anything else (the root README, `.github/`, ...) selects nothing.

  The selected libraries are expanded to every library that depends on them (the same
  selection `tools/gate` uses; `--only-changed` turns that off). The application is run only
  when it is selected, when it depends on a selected library, or with `--all`. Package names
  may omit the `orbital_` prefix; `tools` names the tools project.

  ## Running

  Cargo runs locked and offline, ignoring Mix arguments. Mix runs `mix test`, `--jobs` at a time (default 2; some suites need
  more than 1 GB). Each project's output is written to a log file (the directory is printed).
  A line is printed per finished project, failures show ExUnit excerpts and the log tail, and a summary
  table closes the run. The exit status is non-zero if any project failed.

  Options:

    * `--base REF` the ref to diff against (default `main`)
    * `--all` every project
    * `--only-changed` do not expand to dependents
    * `--dry-run` print the selection with the reason for each project and exit
    * `--jobs N` projects run at the same time (default 2)
    * `--root PATH` the workspace root (default: found from the current directory)
    * `-- ARGS` passed to `mix test` in every project
  """

  @impl Mix.Task
  def run(args) do
    {own, pass_through} = split_pass_through(args)

    {opts, names} =
      OptionParser.parse!(own,
        strict: [
          base: :string,
          all: :boolean,
          only_changed: :boolean,
          dry_run: :boolean,
          jobs: :integer,
          root: :string
        ]
      )

    if names != [] and opts[:all],
      do: Mix.raise("name packages or pass --all, not both")

    jobs = Keyword.get(opts, :jobs, 2)
    if jobs < 1, do: Mix.raise("--jobs must be at least 1")

    root = Keyword.get_lazy(opts, :root, fn -> Repo.root!() end) |> Path.expand()
    discovered = Gate.discover(root)
    {source, header} = source(root, names, opts)
    selection = TestPlan.select(root, discovered, source, dependents: !opts[:only_changed])

    Mix.shell().info(header)
    print_selection(selection, opts[:dry_run])

    cond do
      selection.entries == [] ->
        Mix.shell().info("No tests selected.")

      opts[:dry_run] ->
        for {{cmd, args}, entries} <-
              Enum.group_by(selection.entries, &TestRunner.command(&1, pass_through)) do
          Mix.shell().info(
            "Would run: #{cmd} #{Enum.join(args, " ")} in #{length(entries)} project(s), #{jobs} at a time."
          )
        end

      true ->
        results = TestRunner.run(selection.entries, jobs: jobs, args: pass_through)
        Mix.shell().info(TestRunner.summary(selection.entries, results))
        if Enum.any?(results, &(&1.status != 0)), do: exit({:shutdown, 1})
    end
  end

  @doc false
  def split_pass_through(args) do
    case Enum.split_while(args, &(&1 != "--")) do
      {own, []} -> {own, []}
      {own, ["--" | rest]} -> {own, rest}
    end
  end

  defp source(root, names, opts) do
    cond do
      opts[:all] -> {:all, "Selection: --all"}
      names != [] -> {{:names, names}, "Selection: #{Enum.join(names, ", ")}"}
      true -> changed_source(root, opts)
    end
  end

  defp changed_source(root, opts) do
    changes = TestPlan.changed_files(root, Keyword.get(opts, :base, "main"))

    header =
      "Selection: #{length(changes.files)} file(s) changed since " <>
        "#{short(changes.merge_base)} (merge-base with #{changes.base}), plus working tree"

    {{:files, changes.files}, header}
  end

  defp short(sha), do: String.slice(sha, 0, 9)

  defp print_selection(%{entries: entries, ignored: ignored}, dry_run?) do
    width = entries |> Enum.map(&String.length(Atom.to_string(&1.name))) |> Enum.max(fn -> 0 end)

    for entry <- entries do
      Mix.shell().info(
        "  #{String.pad_trailing(Atom.to_string(entry.name), width)}  #{TestPlan.describe(entry.reasons)}"
      )
    end

    if dry_run? == true and ignored != [] do
      shown = ignored |> Enum.take(5) |> Enum.map_join(", ", &elem(&1, 0))
      more = if length(ignored) > 5, do: " (+#{length(ignored) - 5} more)", else: ""

      Mix.shell().info(
        "  ignored #{length(ignored)} file(s) that select no tests: #{shown}#{more}"
      )
    end
  end
end
