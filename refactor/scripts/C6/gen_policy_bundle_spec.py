#!/usr/bin/env python3 -I
"""C6: generate PolicyBundleSpec's action_rule fields from the exported policy_bundle schema."""
import json, sys
root = sys.argv[1]
d = json.load(open(f"{root}/packages/orbital_dynamics/schemas/policy_bundle.v1.schema.json"))
ar = d["properties"]["approval_policy"]["properties"]["action_rules"]["items"]["properties"]
CLASS = "enum({OrbitalDynamics.Policy, :capabilities, [], :classifications})"
CAD = "enum({OrbitalDynamics.Policy, :capabilities, [], :cadence_import_statuses})"
SPECIAL = {"id": ":stable_id", "classification": CLASS, "policy_classification": CLASS,
           "cadence_import_status": CAD,
           "policy_classifications": f"list_of({CLASS})", "cadence_import_statuses": f"list_of({CAD})"}
TEMPLATE = """defmodule OrbitalDynamics.Policy.PolicyBundleSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "policy_bundle.v1",
    family: "policy_bundle",
    version: 1,
    nested_contracts: ["policy_decision.v1", "approval_requirement.v1"]

  schema_contract_field()
  field :id, :stable_id, required: true

  field :approval_policy, :object, required: true do
    field :auto_approvable_approval_count_limit, :number
    field :auto_approvable_risk_limit, :number
    field :blocked_risk_types, list_of(:string)
    field :operator_review_risk_limit, :number

    field :action_rules, list_of(:object) do
@@FIELDS@@
    end
  end

  field :description, :string
  field :provenance, :map
  field :assumptions, :map

  field :model_limits, list_of(enum({OrbitalDynamics.Policy, :capabilities, [], :known_limits}))

  # Transitional bridge (SPEC_GUIDE, "Bridging"): the bundle id/provenance and assumption
  # cross-checks and the action-rule semantics still live in the hand-written validator.
  def semantic_checks(artifact, path),
    do: OrbitalDynamics.Contracts.PolicyValidation.validate_bundle([], path, artifact)
end
"""
lines = []
for k in sorted(ar):
    v = ar[k]
    if k in SPECIAL: t = SPECIAL[k]; opt = ""
    elif v == {"type": "number"}: t, opt = ":number", ""
    elif v == {"type": "string"}: t, opt = ":string", ""
    elif v == {"type": "boolean"}: t, opt = ":boolean", ""
    elif v == {"type": "array", "items": {"type": "string"}}: t, opt = "list_of(:string)", ""
    elif v == {"type": "integer", "minimum": 0}: t, opt = ":integer", ", min: 0"
    elif v == {"type": "number", "minimum": 0}: t, opt = ":number", ", min: 0"
    elif k == "station_calendar_reserved_by": t, opt = ":json_term", ', schema: %{"type" => ["string", "array"], "items" => %{"type" => "string"}}'
    else: raise SystemExit(f"unhandled {k} {v}")
    lines.append(f"      field :{k}, {t}{opt}")
body = "\n".join(lines)
print(TEMPLATE.replace("@@FIELDS@@", body))
