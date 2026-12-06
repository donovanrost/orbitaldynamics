#!/usr/bin/env bash
# BF5b: apply namespace-merge renames. Usage: refactor/scripts/BF5b/apply_rename.sh <map-name>... [--dry-run]
# Each <map-name> is a file refactor/scripts/BF5b/<map-name>.exs.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
cd "$ROOT/tools/orbital_workspace_tools"
args=(--verbose)
for a in "$@"; do
  case "$a" in
    --*) args+=("$a") ;;
    *) args+=(--map "$ROOT/refactor/scripts/BF5b/$a.exs") ;;
  esac
done
mix orbital.rename "${args[@]}" --root "$ROOT"
