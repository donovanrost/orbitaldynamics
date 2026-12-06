defmodule OrbitalDynamics.CampaignPlanner.RealizedStateSnapshotSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "realized_state_snapshot.v2",
    family: "realized_state_snapshot",
    version: 2,
    nested_contracts: ["realized_activity.v1", "operator_review_package.v2"]

  schema_contract_field()

  field :activities,
        list_of(nested(OrbitalDynamics.CampaignPlanner.RealizedStateSnapshotSpec.Activities)),
        required: true

  field :spacecraft_states, list_of(:object), required: true do
    field :scenario_id, :stable_id, required: true
    field :antenna_available, :boolean
    field :degraded, :boolean
    field :incompatible_activity_types, list_of(:string)
    field :metadata, :map, schema: %{"additionalProperties" => true}
    field :mode, :string
    field :payload_available, :boolean
    field :payload_status, :string
    field :source, :map, schema: %{"additionalProperties" => true}
    field :spacecraft_id, :stable_id
    field :status, :string
  end

  field :metadata, nested(OrbitalDynamics.CampaignPlanner.RealizedStateSnapshotSpec.Metadata),
    required: true

  field :operator_review_package, :map

  field :model_limits,
        list_of(
          enum([
            "provider_feedback_snapshot_only",
            "no_ground_truth_reconstruction",
            "no_schedule_mutation",
            "no_subsystem_state_estimation"
          ])
        )

  # Bridge (SPEC_GUIDE "Bridging"): the hand validator still owns the cross-field checks.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.CampaignPlanner.RealizedStateSnapshotSpec.Checks.validate(
        [],
        path,
        artifact
      )
end
