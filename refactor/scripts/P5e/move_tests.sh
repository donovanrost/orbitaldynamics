#!/usr/bin/env bash
# P5e: move the replanning-only evidence tests to orbital_replanning_evidence (module names follow), and the two
# campaign tests that call replanning-only modules to orbital_replanning (needs campaign + replanning_evidence).
set -euo pipefail
cd "$(git rev-parse --show-toplevel)/packages"
SRC=orbital_campaign_evidence/test/orbital/campaign_evidence
DST=orbital_replanning_evidence/test/orbital/replanning_evidence
for f in $(grep -rl "Orbital.ReplanningEvidence" orbital_campaign_evidence/test --include=*_test.exs); do
  rel=${f#$SRC/}
  mkdir -p "$DST/$(dirname "$rel")"
  git mv "$f" "$DST/$rel"
  sed -i '' 's/^defmodule Orbital\.CampaignEvidence\./defmodule Orbital.ReplanningEvidence./' "$DST/$rel"
done
mkdir -p orbital_replanning/test/orbital/replanning/planner
for t in repair_candidate_refresh_model_limits_source_test strategy_source_report_registry_test; do
  git mv orbital_campaign/test/orbital/campaign/planner/$t.exs orbital_replanning/test/orbital/replanning/planner/$t.exs
  sed -i '' 's/^defmodule Orbital\.Campaign\.Planner\./defmodule Orbital.Replanning.Planner./' orbital_replanning/test/orbital/replanning/planner/$t.exs
done
