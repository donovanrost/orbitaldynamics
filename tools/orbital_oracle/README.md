# orbital_oracle

Behaviour oracle for the package decomposition (refactor/DAG.md, node S1). It regenerates a
deterministic corpus of artifacts from the library and diffs two corpora with canonical JSON.
It path-depends on `packages/orbital_dynamics` (and so on core and planning) and drives them
only through public mix tasks and public functions.

## Usage

    tools/oracle generate [--quick] [DIR]    # DIR defaults to $ORBITAL_ORACLE_HOME/baseline
    tools/oracle diff A B [--tolerance 1.0e-12] [--max-paths 20]
    tools/oracle check                       # generate into $ORBITAL_ORACLE_HOME/current-<checkout>, diff vs baseline

`ORBITAL_ORACLE_HOME` defaults to
`/Users/donovanrost/.herdr/worktrees/ex-orbital-dynamics/worktree-some-more-refactoring/.oracle`
(gitignored, shared by all worktrees). `diff` exits 1 on any difference.

First use in a fresh worktree: `refactor/scripts/bootstrap_worktree.sh <src>` clones
`tools/orbital_oracle/{deps,_build}`; otherwise run `HEX_OFFLINE=1 mix deps.get` in this directory.

Runtime: a full generate is about 40 s warm (after compiling, which takes about 100 s cold).
`--quick` drops two slow studies and most mission runs and saves only a few seconds; the schema
export (about 10-20 s) dominates.

## What the corpus contains (about 395 files, 139 MB)

| Corpus path | Produced by |
|---|---|
| `schemas/*.json`, `schemas/orbital_dynamics.schema_bundle.v1.json` | `mix orbital_dynamics.schema.export --all --directory D --output F` |
| `schemas/study_manifest.schema.json` | `mix orbital_dynamics.manifest.schema.export --output F` |
| `study_results/<study>.json` (one per `packages/orbital_dynamics/studies/*.json` manifest) | `mix orbital_dynamics.study.run --manifest M --output F --run-id <name>-oracle --generated-at 2026-05-14T00:00:00Z` |
| `study_results/leo_constellation_campaign_{repair_v2,strategy_v3}.json` | `mix orbital_dynamics.campaign.run --type repair\|strategy --request R --output F` |
| `study_results/campaign_request_lint_v1.json` | `mix orbital_dynamics.campaign.lint --type repair --request R --output F` |
| `study_results/policy_bundle_*.json` | `mix orbital_dynamics.policy.export --all --directory D` |
| `study_results/manifest_field_reference.json` | `mix orbital_dynamics.manifest.reference --output F --format json` |
| `study_results/leo_access_demo.json` | `mix orbital_dynamics.study.demo --output F --run-id ... --generated-at ...` |
| `validation/{checked_in,generated}/*.json` | `OrbitalDynamics.Schema.lint_file_report/1` over every checked-in `study_results/*.json` and every generated one (input path scrubbed) |
| `mission/run_*.json` | `mix orbital_dynamics.mission.run --manifest priv/studies/X.json --output F --compact` (orbital_mission_reference priv/studies) |
| `mission/operations_*/`, `attitude_*/`, `resolution_*/` | `mix orbital_dynamics.mission.{operations,attitude,resolution}` (orbital_mission_reference priv/studies) |
| `_jobs.json` | per-job status; failures are recorded as `error: <message>` and are part of the diff |

`study_mission_plan_checkout` currently errors by design of the baseline (see BUGS BUG-S1-1);
its error text is in `_jobs.json`, so a change in that behaviour shows up as a diff.

## Entry points that renames must update

All of them are declared as data in `lib/orbital_oracle/jobs.ex`, except two function calls in
`lib/orbital_oracle.ex`:

- mix task names above (`orbital_dynamics.*`), including `--type`/option names;
- `OrbitalDynamics.Schema.lint_file_report/1` (`lib/orbital_oracle.ex`, `run_job({:lint_files, _}, ...)`);
- dependency name `:orbital_dynamics` and `package_path("orbital_dynamics")` (`lib/orbital_oracle.ex`, `lib/orbital_oracle/jobs.ex`);
- package directory names in `Jobs.package_dir/1` (`orbital_dynamics`, `orbital_mission_reference`);
- study file lists: `@non_manifests`, `@request_studies`, `@slow_studies`, `@mission_runs` in `jobs.ex`.

If a node moves a task to another package or renames it, edit `jobs.ex` and regenerate nothing:
the corpus layout must stay identical so `tools/oracle check` keeps working. If a node changes
artifact content on purpose, declare it in `refactor/oracle_expected.md`.

## Determinism and volatile fields

Two successive generates diff to nothing once the fields in `lib/orbital_oracle/volatile.ex`
are ignored (run timestamps, durations, phase timings, byte counts that embed them, mission
case wall-clock). Each entry carries its reason. The generated files themselves are not
modified; only the diff ignores those paths. Floats compare with relative tolerance 1.0e-12.

## Left out on purpose

`mission.assessment` over `constellation_assessment` (45 s, 280 MB of snapshots), benchmarks
(wall-clock results), and other mission tasks that read existing snapshots (`explain`,
`validate`, `checkpoint`, `check_baseline`, `sweep`, `scaling`, `workload`, `wheels`).

## Reference corpora

- `baseline/`: the S1 pre-refactor corpus. Milestones diff against it (`--against baseline`).
- `integration/`: the corpus of the current integration tip. The orchestrator regenerates it after
  each merge, and `tools/oracle check` uses it by default, so a node's diff contains only its own
  changes.
