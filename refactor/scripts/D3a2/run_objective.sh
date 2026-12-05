#!/bin/sh
# usage: run_objective.sh LISTFILE [more files...]  (files relative to campaign_planner/)
root="$(cd "$(dirname "$0")/../../.." && pwd)"
list="$1"; shift
cd "$root/packages/orbital_dynamics/lib/orbital_dynamics/campaign_planner" || exit 1
python3 -I "$root/refactor/scripts/D3a2/decallback.py" $(cat "$root/$list") "$@"
