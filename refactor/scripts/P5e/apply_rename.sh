#!/usr/bin/env bash
# P5e: apply the evidence-split renames. Usage: refactor/scripts/P5e/apply_rename.sh <map-name>... [--dry-run]
# Each <map-name> is a file refactor/scripts/P5e/<map-name>.exs.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
cd "$ROOT/tools/orbital_workspace_tools"
args=(--verbose)
for a in "$@"; do
  case "$a" in
    --*) args+=("$a") ;;
    *) args+=(--map "$ROOT/refactor/scripts/P5e/$a.exs") ;;
  esac
done
mix orbital.rename "${args[@]}" --root "$ROOT"
