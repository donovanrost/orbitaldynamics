#!/usr/bin/env bash
# R2: apply the rename maps for the seven R2 packages (plus keep.exs). Run from the repo root.
# Usage: refactor/scripts/R2/apply_rename.sh [--dry-run]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
cd "$ROOT/tools/orbital_workspace_tools"
args=()
for p in activity contacts governance link resources timeline; do args+=(--map "$ROOT/refactor/renames/orbital_$p.exs"); done
args+=(--map "$ROOT/refactor/renames/keep.exs")
mix orbital.rename "${args[@]}" --root "$ROOT" --verbose "$@"
