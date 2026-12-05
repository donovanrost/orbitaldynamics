#!/bin/sh
# Usage: gen_spec.sh <contract> <Module> <out-dir>
# Generates a spec (root + fragments) from the exported schema, with the post-R1 DSL name.
set -e
root="$(cd "$(dirname "$0")/../../.." && pwd)"
n="$1"; mod="$2"; out="$3"
tmp="$(mktemp -d)"
cd "$root/packages/orbital_dynamics"
mix compile >/dev/null 2>&1
mix run ../../refactor/scripts/C2/dump_contract.exs "$n" > "$tmp/c.json"
python3 -I ../../refactor/scripts/C2/schema_to_spec.py --contract "$tmp/c.json" \
  --schema "schemas/$n.schema.json" --module "$mod" --out "$out" > /dev/null
for f in "$out"/*.ex; do
  sed -i '' 's/OrbitalDynamics\.Artifact\.Spec/Orbital.Artifact.Spec/g' "$f"
done
ls "$out"
# Replace the per-root copies of the shared policy/activity fragments by the shared modules.
cd "$out"
for f in activity_context approval_requirements approval_rule_matches authority_context \
         authority_context_evaluation escalations policy_decision policy_decision2 provenance provenance2 rule_matches; do
  rm -f "$f.ex"
done
for f in *.ex; do
  perl -pi -e 's/OrbitalDynamics\.[A-Za-z0-9.]*Spec\.(ActivityContext|ApprovalRequirements|ApprovalRuleMatches|AuthorityContext|AuthorityContextEvaluation|Escalations|Provenance)\b/OrbitalDynamics.Communications.SpecFragments.$1/g; s/OrbitalDynamics\.[A-Za-z0-9.]*Spec\.PolicyDecision2?\b/OrbitalDynamics.Communications.SpecFragments.PolicyDecision/g; s/OrbitalDynamics\.[A-Za-z0-9.]*Spec\.Provenance2\b/OrbitalDynamics.Communications.SpecFragments.Provenance/g; s/OrbitalDynamics\.[A-Za-z0-9.]*Spec\.RuleMatches\b/OrbitalDynamics.Communications.SpecFragments.ApprovalRuleMatches/g' "$f"
done
