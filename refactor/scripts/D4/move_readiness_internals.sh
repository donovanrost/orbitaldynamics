#!/bin/sh
# D4 item 1: move OperationalReadiness internals used by campaign code to CampaignEvidence.
set -e
cd "$(dirname "$0")/../../../packages/orbital_dynamics"
for m in availability_reasons:AvailabilityReasons summary_lineage:SummaryLineage source_identity:SourceIdentity; do
  f=${m%%:*}; M=${m##*:}
  git mv lib/orbital_dynamics/operational_readiness/$f.ex lib/orbital_dynamics/campaign_evidence/$f.ex
  grep -rl "OperationalReadiness\.$M" lib test | xargs sed -i '' "s/OrbitalDynamics\.OperationalReadiness\.$M/OrbitalDynamics.CampaignEvidence.$M/g; s/OperationalReadiness\.$M/CampaignEvidence.$M/g"
done
