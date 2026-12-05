#!/bin/sh
# Rebuilds the C5g spec modules from the exported schemas (idempotent): generate, dedupe, vocab,
# bridges, hand edits, format. Needs /private/tmp/claude-501/c5g/vocab.json (dump_vocab.exs).
set -e
cd "$(dirname "$0")/../../.."
P=packages/orbital_dynamics/lib/orbital_dynamics/contracts
while IFS="	" read -r name mod reg; do [ $name = execution_report ] || rm -rf $P/${name}_spec; done < refactor/scripts/C5g/specs.tsv
rm -rf $P/operational_fragments
refactor/scripts/C5g/generate.sh
python3 -I refactor/scripts/C5g/prune.py
python3 -I refactor/scripts/C5g/dedupe.py
python3 -I refactor/scripts/C5g/vocab.py /private/tmp/claude-501/c5g/vocab.json
python3 -I refactor/scripts/C5g/bridges.py
python3 -I refactor/scripts/C5g/hand_edits.py
(cd packages/orbital_dynamics && mix format && mix format)  # formatting is only idempotent on the second pass
