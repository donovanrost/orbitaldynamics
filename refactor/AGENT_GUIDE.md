# Agent guide: executing a DAG node

You are executing one node of [DAG.md](DAG.md). The target architecture is in [PLAN.md](PLAN.md).
Read both, plus the reports of your node's dependencies in `refactor/nodes/`, before changing
anything.

## Ground rules

1. **Stay in scope.** Change only what your node's section lists.
   - If something outside scope must change to make yours compile, make the smallest possible
     change and list it under "Out-of-scope edits" in your report.
   - Do not start adjacent cleanups you notice. Record them under "Follow-ups" instead.
2. **Mechanical changes use scripts.** For renames, moves and bulk rewrites, write a script, run
   it, and commit it under `refactor/scripts/<NODE-ID>/`, so the change can be replayed if your
   branch has to be redone after a conflict. Use `python3 -I` or `elixir`.
3. **Do not run full test suites.** They are slow and reserved for milestone nodes (M*). Run the
   gate (below) plus the specific test files you moved, wrote or materially changed.
4. **Bugs are allowed; undocumented bugs are not.**
   - If a targeted test fails or the oracle shows an unintended diff and the fix is not obvious
     and in scope, log it in `refactor/BUGS.md` and move on.
   - Never delete, weaken or `@tag :skip` a test to make it pass unless your node says to. If you
     must skip one, log a BUGS.md entry that names it.
5. **Record design choices.** When the brief leaves something open and you decide it, add an
   entry to `refactor/DECISIONS.md`. When you deviate from PLAN.md, record that there too, with
   the reason.
6. **Intentional shape changes are declared.**
   - If your node changes artifact or report content on purpose (field renames, version bumps,
     identifier changes), add an entry to `refactor/oracle_expected.md`.
   - Regenerate affected fixtures (`study_results/`, `schemas/`, golden files) in the same
     commit as the code change.
7. **Never push.** Never touch `main`. Commit only on your node branch.

## Code standards for new or rewritten code

- Data declarations over code. Where many modules repeat a pattern, write one engine and
  declare the variations as data.
- No callback-injection keyword lists (`callbacks: [...]`, `Keyword.fetch!(callbacks, ...)`)
  used to pass pure helpers around. Call the helper module directly.
- No private copies of `encode_value`, `stringify_keys`, `compact_map`, `numeric_or_nil`,
  `stable_id_or_nil`, `maybe_put`, canonical JSON or SHA-256 helpers. Use `Artifact.Encoding`
  (from node A2 on).
- No `String.to_atom/1` on data.
- No `inspect(__MODULE__)` or module-name strings in artifact content (from node A1 on).
  Use declared identifiers.
- No engine code that matches on a concrete plugin module. Use behaviour callbacks.
- Prefer files under ~800 lines. Every new public module has a `@moduledoc`.
- `lib/` code must not read files by relative working-directory paths. Use
  `Application.app_dir/2` or priv.
- Keep lists in shared registration files (mix.exs deps, `layers.exs`, `packages.exs`,
  catalogue lists) **sorted alphabetically, one entry per line**, to minimise merge conflicts.

## The gate (run before every commit you intend to keep)

From node S2 onward:

    tools/gate <package> [<package> ...]

It runs, for each listed package **and every package that depends on it**:

- `mix compile --force --warnings-as-errors`: compile errors plus the Elixir 1.19 type checker;
- `mix format --check-formatted`;
- `mix test --exclude test --warnings-as-errors`: compiles every test file without running any;
- `mix orbital.layers`: the per-package layer rules.

At the workspace root it also runs `mix orbital.packages` (allowed package dependencies). The
workbench app is excluded.

Before S2 exists, run those commands by hand in each affected package. The gate must be green
when you finish. If you cannot make it green within scope, stop and report BLOCKED (below).

**Targeted tests:** run `mix test <files>` for every test file you moved, created or
substantially edited, in the package it now lives in.

**Oracle:** if your node can change runtime behaviour (anything beyond a pure move or rename),
run `tools/oracle check`.
- It regenerates the corpus from your checkout (about 40s) and diffs it against the
  **integration corpus**, the state of the integration branch when your node started. So the diff
  shows only your node's changes.
- Absolute checkout paths and `git_revision` are ignored automatically.
- Every diff must either be declared in `oracle_expected.md` or be logged as a bug.
- `tools/oracle check --against baseline` diffs against the pre-refactor S1 baseline. That is for
  milestones only.

## Git

- You work in your own worktree on branch `decomp/<NODE-ID>`, created from the integration
  branch `decomp/integration` after your dependencies were merged.
- Make small logical commits titled `[<NODE-ID>] <imperative summary>`. Using `--no-verify` is
  fine; the gate replaces precommit.
- Do not merge anything. The orchestrator merges your branch into `decomp/integration`.
- Never use bare `git stash`. The stash is shared across worktrees.

## Moving code between packages

- Use `git mv` so history follows the file.
- Move a module's tests with it, into the lowest package whose code the test uses.
  - Shared test helpers go into that package's `test/support`.
  - A test that still needs top-package code (e.g. the central `Schema` before phase 2) stays
    where it is. Note that in your report.
- New packages are created with `mix orbital.new_package <name> --deps a,b` (from S2). This
  writes mix.exs, `layers.exs`, formatter, test_helper, README and the workspace registration.
- For every module you move into a new package, add `Old.Module.Name => New.Module.Name`
  to `refactor/renames/<package>.exs`, using the target namespace from PLAN.md. **Do not apply
  the rename.** The rename barriers (R1/R2/R3) do that.
- Update `packages.exs` and each affected package's `layers.exs`.

## Finishing: the node report

Write `refactor/nodes/<NODE-ID>.md` and commit it last:

```
# <NODE-ID> <title>
Status: DONE | PARTIAL | BLOCKED
## What changed
## Gate
(commands run, result)
## Targeted tests
(files, result)
## Oracle
(ran? diffs? declared in oracle_expected.md?)
## Out-of-scope edits
## Bugs logged
(BUGS.md ids)
## Decisions logged
(DECISIONS.md ids)
## Follow-ups / notes for downstream nodes
```

Status meanings:
- **PARTIAL:** the gate is green but part of the scope was not done; list what remains.
- **BLOCKED:** the gate cannot be made green. Commit what you have, describe the blocker
  precisely, and stop. Do not hack around it.

## Ledger formats

`refactor/BUGS.md`: append one entry per bug.

```
## BUG-<NODE-ID>-<n>: <one line>
- Node: <NODE-ID>  | Tags: <package>, [workbench], [oracle], [test]
- Symptom: <failing test / oracle diff / observed behaviour>
- Suspected cause: <...>
- Files: <paths>
- Status: open
```

`refactor/DECISIONS.md`: append one entry per decision.

```
## DEC-<NODE-ID>-<n>: <one line>
- Context / options considered / choice / consequence for downstream nodes
```

`refactor/oracle_expected.md`: append one entry per intentional change.

```
## <NODE-ID>: <one line>
- Artifacts affected: <names or globs>
- Change: <e.g. field "planner" now "campaign_planner.v1" instead of "OrbitalDynamics.CampaignPlanner.V1">
```
