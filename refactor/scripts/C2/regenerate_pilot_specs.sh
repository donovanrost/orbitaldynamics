#!/bin/sh
# Regenerates the contact_allocation_report.v1 and campaign_plan.v1 pilot specs from the
# schemas as they were before C2 (git 3ea5b2d89) and re-applies the hand edits.
set -e
cd "$(dirname "$0")/../../.."
D=packages/orbital_dynamics
C=refactor/scripts/C2
for n in contact_allocation_report campaign_plan; do
  git show 3ea5b2d89:$D/schemas/$n.v1.schema.json > /tmp/$n.v1.schema.json
done
rm -rf $D/lib/orbital_dynamics/contracts/contact_allocation_report_spec $D/lib/orbital_dynamics/contracts/campaign_plan_spec
python3 -I $C/schema_to_spec.py --contract $C/contact_allocation_report.v1.contract.json --schema /tmp/contact_allocation_report.v1.schema.json --module OrbitalDynamics.Contracts.ContactAllocationReportSpec --out $D/lib/orbital_dynamics/contracts/contact_allocation_report_spec --catalog OrbitalDynamics.Contracts.RegistryCatalog >/dev/null
python3 -I $C/schema_to_spec.py --contract $C/campaign_plan.v1.contract.json --schema /tmp/campaign_plan.v1.schema.json --module OrbitalDynamics.Contracts.CampaignPlanSpec --out $D/lib/orbital_dynamics/contracts/campaign_plan_spec --catalog OrbitalDynamics.Contracts.RegistryCatalog >/dev/null
python3 -I $C/edit_pilot_specs.py $D/lib/orbital_dynamics/contracts
(cd $D && mix format lib/orbital_dynamics/contracts/*_spec/*.ex)
