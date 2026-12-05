#!/bin/sh
# Rebuilds every C5b spec module from the exported schemas (idempotent). Needs
# /tmp/c5b.<contract>.json dumps (generate.sh without --gen-only) and vocab.json (dump_vocab.exs).
set -e
cd "$(dirname "$0")/../../.."
L=packages/orbital_planning/lib/orbital_dynamics
rm -rf $L/timeline/*_spec $L/policy/*_spec $L/authority_context/*_spec $L/maneuver_review/*_spec $L/activity/*_spec $L/activity_template_catalog/*_spec $L/planning/artifact_fragments
refactor/scripts/C5b/generate.sh --gen-only
python3 -I refactor/scripts/C5b/dedupe.py
python3 -I refactor/scripts/C5b/vocab.py "${1:-/private/tmp/claude-501/vocab.json}"
python3 -I refactor/scripts/C5b/bridges.py
python3 -I refactor/scripts/C5b/hand_edits.py
(cd packages/orbital_planning && mix format $(find lib test -name "*.ex" -o -name "*.exs"))
(cd packages/orbital_planning && mix format $(find lib test -name "*.ex" -o -name "*.exs"))  # idempotent only on the second pass
