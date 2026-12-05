#!/bin/sh
# Usage: refactor/scripts/C5a/gen.sh <contract-name> <Module> <out-dir>
# Generates the spec skeleton from the exported schema + registry entry (needs /tmp/c5a/<name>.contract.json
# from refactor/scripts/C2/dump_contract.exs, run in packages/orbital_dynamics).
set -e
cd "$(dirname "$0")/../../.."
python3 -I refactor/scripts/C2/schema_to_spec.py --contract /tmp/c5a/$1.contract.json \
  --schema packages/orbital_dynamics/schemas/$1.schema.json --module "$2" --out "$3"
