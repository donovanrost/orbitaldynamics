#!/bin/sh
# Usage: refactor/scripts/C5a/record.sh <contract-name> [write]   (rows come from artifacts.tsv)
# Columns: contract, spec module, old module path (repo-relative, at the bootstrap commit),
#          old module, package dir that receives the fixtures.
set -e
cd "$(dirname "$0")/../../.."
row=$(awk -F'\t' -v n="$1" '$1==n' refactor/scripts/C5a/artifacts.tsv)
[ -n "$row" ] || { echo "no row for $1" >&2; exit 2; }
c=$(echo "$row" | cut -f1); s=$(echo "$row" | cut -f2); p=$(echo "$row" | cut -f3); o=$(echo "$row" | cut -f4); d=$(echo "$row" | cut -f5)
cd packages/orbital_dynamics
exec mix run ../../refactor/scripts/C5a/record.exs "$c" "$s" "$p" "$o" "../../$d" $2
