#!/bin/sh
# C5g: generate raw spec modules (schema_to_spec.py) for the 13 generated artifacts into
# contracts/<name>_spec/. The registry entries were dumped once (dump_contract.exs) into
# refactor/scripts/C5g/contracts/ before the old registry modules were deleted.
set -e
BASE=a1a53a662  # integration tip C5g started from
cd "$(dirname "$0")/../../.."
P=packages/orbital_dynamics/lib/orbital_dynamics/contracts
while IFS="	" read -r name mod reg; do
  [ $name = execution_report ] && continue  # hand-written spec (refactor/scripts/C5g/hand)
  # the pre-C5g exported schema (the spec must reproduce it, except for the declared fixes)
  git show $BASE:packages/orbital_dynamics/schemas/$name.v1.schema.json > /private/tmp/claude-501/c5g/$name.schema.json
  python3 -I refactor/scripts/C2/schema_to_spec.py --contract refactor/scripts/C5g/contracts/$name.json \
    --schema /private/tmp/claude-501/c5g/$name.schema.json --module $mod --out $P/${name}_spec >/dev/null
done < refactor/scripts/C5g/specs.tsv
