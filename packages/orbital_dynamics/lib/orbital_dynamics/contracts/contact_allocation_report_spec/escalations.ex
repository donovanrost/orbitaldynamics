defmodule OrbitalDynamics.Contracts.ContactAllocationReportSpec.Escalations do
  @moduledoc false

  use OrbitalDynamics.Artifact.Spec, fragment: true

  field :classification,
        enum(["auto_approvable", "operator_review_required", "blocked_by_policy"])

  field :escalation_level, :string
  field :escalation_queue, :string
  field :escalation_role, :string
  field :required_authority, :string
  field :rule_id, :stable_id
  field :sla_s, :number
end
