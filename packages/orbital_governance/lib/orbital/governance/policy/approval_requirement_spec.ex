defmodule Orbital.Governance.Policy.ApprovalRequirementSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "approval_requirement.v2",
    family: "approval_requirement",
    version: 2,
    nested_contracts: []

  schema_contract_field()
  field(:activity_id, :stable_id, required: true)
  field(:activity_type, :string, required: true)
  field(:action, :string, required: true)
  field(:reason, :string, required: true)
  field(:activity_context, nested(Orbital.Activity.ArtifactFragments.ActivityContext))

  field(
    :approval_rule_matches,
    list_of(nested(Orbital.Governance.ArtifactFragments.RuleMatches))
  )

  field(:policy_bundle_id, :stable_id)

  field(
    :policy_classification,
    enum({Orbital.Governance.Policy, :capabilities, [], :classifications})
  )

  field :policy_decision, :object do
    field(:classification, enum({Orbital.Governance.Policy, :capabilities, [], :classifications}))

    field :escalations, list_of(:object) do
      field(
        :classification,
        enum({Orbital.Governance.Policy, :capabilities, [], :classifications})
      )

      field(:escalation_level, :string)
      field(:escalation_queue, :string)
      field(:escalation_role, :string)
      field(:required_authority, :string)
      field(:rule_id, :stable_id)
      field(:sla_s, :number)
    end

    field(:policy_bundle_id, :stable_id)
  end

  field(:required_authority, :string)

  field(
    :requirement_type,
    enum([
      "contact_schedule_change",
      "observation_reassignment",
      "maneuver_timing_change",
      "downstream_window_review",
      "strategic_addition",
      "cancellation",
      "command_review",
      "health_check_review",
      "operator_review"
    ])
  )

  field(:rule_id, :stable_id)

  # Transitional bridge (SPEC_GUIDE, "Bridging"): the cross-field, replay and nested-contract
  # checks still live in the hand-written validator. Primitive field checks are derived above
  # and run first, so this only runs on artifacts that pass them.
  def semantic_checks(artifact, path),
    do:
      Orbital.Governance.Policy.ApprovalRequirementSpec.Checks.validate(
        [],
        path,
        artifact,
        Orbital.Governance.Policy.model_limits(),
        Orbital.Governance.Contracts.PolicyFieldGroups.rule_match()
      )
end
