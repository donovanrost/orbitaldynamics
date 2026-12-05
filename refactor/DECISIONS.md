# Decision log

Append entries in the format given in AGENT_GUIDE.md.

## DEC-S1-1: oracle drives mix tasks in-process, with cwd set to the owning package
- Context: study manifests and requests are given as package-relative paths (`studies/...`); tasks live in three packages.
- Choice: `tools/orbital_oracle` calls `Mix.Task.rerun/2` for each public task with the package directory as cwd, rather than shelling out, so one compile serves every job and a failing job is recorded (`_jobs.json`) without stopping the run.
- Consequence: renamed tasks are updated in `lib/orbital_oracle/jobs.ex` only.

## DEC-S1-2: volatile fields are ignored at diff time, not scrubbed at generate time
- Context: study artifacts embed wall-clock timestamps, durations and phase timings; mission assessments embed `observed_elapsed_ms`.
- Choice: the list is `tools/orbital_oracle/lib/orbital_oracle/volatile.ex` (file glob, JSON path prefix, reason). Found by generating twice and diffing; nothing else varied.
- Consequence: corpora stay raw artifacts. New volatile fields must be added there and recorded here.

## DEC-S1-3: corpus scope trimmed to keep a full generate near 40 s
- Choice: omitted `mission.assessment` on constellation_assessment (45 s, 280 MB) and benchmark tasks. `--quick` exists but saves only seconds because the schema export dominates; `tools/oracle check` always runs full.

## DEC-S1-4: S1 worktree fast-forwarded to decomp/integration
- Context: the agent worktree was created from main-checkout HEAD (no refactor/ directory). Ran `git merge --ff-only decomp/integration` (d8049280) as the orchestrator later instructed. No other history changes.
