defmodule Orbital.Replanning.PlanDeltaSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "plan_delta.v2",
    revision: 2,
    family: "plan_delta",
    version: 2,
    nested_contracts: ["planned_activity.v2", "realized_activity.v2"]

  schema_contract_field()
  field :activity_id, :stable_id, required: true
  field :activity_type, :string, required: true
  field :status, :string, required: true
  field :repair_action, :string, required: true
  field :reason, :string
  field :requires_approval, :boolean
  field :replacement_activity_id, :stable_id
  field :source_timeline_id, :stable_id
  field :replacement_timeline_id, :stable_id
  field :planned, nested(Orbital.Replanning.PlanDeltaSpec.Planned)

  field :realized, :map,
    schema: %{"description" => "Original feedback evidence, including rejected input."}

  field :timeline_link, :map

  field :source_activity_context,
        nested(Orbital.Replanning.PlanDeltaSpec.SourceActivityContext)

  field :replacement_activity_context,
        nested(Orbital.Replanning.PlanDeltaSpec.SourceActivityContext)

  # Bridge: the hand validator still owns the cross-field checks.
  def semantic_checks(artifact, path),
    do: Orbital.Replanning.PlanDeltaSpec.Checks.validate([], path, artifact)
end
