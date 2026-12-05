#!/usr/bin/env python3 -I
"""Hand edits applied on top of the converter output for the two generated pilots.

Replays after `schema_to_spec.py` was re-run on the pilots (see regenerate_pilot_specs.sh):
vocabularies from the producer instead of literals, and the transitional semantic bridge.
"""
import re, sys
root = sys.argv[1]  # packages/orbital_dynamics/lib/orbital_dynamics/contracts
d = root + '/contact_allocation_report_spec/'
s = open(d + 'contact_allocation_report_spec.ex').read()
i = s.index('  field :model_limits')
s = s[:i] + '''  field :model_limits, list_of(enum(@model_limits)),
    const: {:source, @model_limits},
    const_message: "must match contact allocation model limits"

  # Transitional bridge (SPEC_GUIDE, "Bridging"): the cross-field, replay and nested-contract
  # checks still live in the hand-written validator. Primitive field checks are derived above
  # and run first, so this only runs on artifacts that pass them.
  def semantic_checks(artifact, path),
    do: OrbitalDynamics.Contracts.ContactAllocationValidation.validate_report_artifact([], path, artifact)
end
'''
s = s.replace('  schema_contract_field()', '''  alias OrbitalDynamics.Communications.ContactAllocation

  @model_limits {OrbitalDynamics.Contracts.ContactAllocationCapabilityContext, :contact_allocation_model_limits, []}

  schema_contract_field()''', 1)
s = s.replace('keys: ["allocated", "deferred", "blocked"]', 'keys: {ContactAllocation, :capabilities, [], :row_statuses}')
s = s.replace('keys: ["allocated", "deferred", "blocked", "policy_blocked"]', 'keys: {ContactAllocation, :capabilities, [], :effective_row_statuses}')
open(d + 'contact_allocation_report_spec.ex', 'w').write(s)
r = open(d + 'rows.ex').read()
r = r.replace('enum(["allocated", "deferred", "blocked"])', 'enum({ContactAllocation, :capabilities, [], :row_statuses})', 1)
r = r.replace('enum(["allocated", "deferred", "blocked", "policy_blocked"])', 'enum({ContactAllocation, :capabilities, [], :effective_row_statuses})', 1)
r = r.replace('  use OrbitalDynamics.Artifact.Spec, fragment: true\n', '  use OrbitalDynamics.Artifact.Spec, fragment: true\n\n  alias OrbitalDynamics.Communications.ContactAllocation\n', 1)
open(d + 'rows.ex', 'w').write(r)
p = root + '/campaign_plan_spec/campaign_plan_spec.ex'
c = open(p).read().rstrip()
assert c.endswith('end')
c = c.replace('field :timeline_activity_precondition_summaries, :map', 'field :timeline_activity_precondition_summaries, :list')
c = c[:-3] + '''
  # Transitional bridge (SPEC_GUIDE, "Bridging"): the cross-field, replay and nested-contract
  # checks still live in the hand-written validator. Primitive field checks are derived above
  # and run first, so this only runs on artifacts that pass them.
  def semantic_checks(artifact, _path),
    do: OrbitalDynamics.Contracts.CampaignArtifactValidation.validate_plan([], artifact)
end
'''
open(p, 'w').write(c)
