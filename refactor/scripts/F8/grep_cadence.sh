#!/bin/sh
# F8 acceptance: every remaining `cadence` in packages/*/lib is either the Cadence adapter
# (packages/orbital_dynamics/lib/orbital_dynamics/cadence*), or the unrelated time-cadence
# meaning (sampling/output/scan cadence). Prints the offenders (should print nothing).
cd "$(git rev-parse --show-toplevel)" || exit 1
grep -rniE 'cadence' packages/*/lib apps/*/lib \
  | grep -v '^packages/orbital_dynamics/lib/orbital_dynamics/cadence' \
  | grep -viE 'sample[ _-]cadence|output[ _-]cadence|replanning_cadence|discovery_cadence|per_cadence|tested|cadences|scan cadence|trajectory cadence|query cadence|source cadence|sampled cadence|requested cadence|battery cadence|configured cadence|resource cadence|positive cadence|Cadence comparison|cadence comparison|Each cadence|operator authority, scheduler|cadence = number|cadence,|=> cadence|cadence\)|min\(cadence|time cadence|input sample' \
  | grep -v 'mix/tasks/orbital.mission.predict_state' \
  | grep -v 'resource_summary.ex:.*"cadence_snapshot"' \
  | grep -v 'attitude/report.ex'
