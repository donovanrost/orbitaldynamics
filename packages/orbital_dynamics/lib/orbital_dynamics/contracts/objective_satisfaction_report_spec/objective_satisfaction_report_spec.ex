defmodule OrbitalDynamics.CampaignPlanner.ObjectiveSatisfactionReportSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "objective_satisfaction_report.v1",
    family: "objective_satisfaction_report",
    version: 1,
    nested_contracts: []

  schema_contract_field()
  field :model, :string, required: true, const: "campaign_v1_selected_activity_objective_summary"
  field :source, :string, required: true
  field :objective_count, :integer, required: true, min: 0

  field :rows, list_of(:object), required: true do
    field :id, :stable_id, required: true
    field :objective, :string, required: true

    field :status,
          enum([
            "met",
            "partial",
            "unmet",
            "selected",
            "candidate_available",
            "no_candidate_window",
            "no_requirement"
          ]),
          required: true

    field :candidate_count, :integer, required: true, min: 0
    field :selected_count, :integer, required: true, min: 0
    field :satisfied_count, :integer, required: true, min: 0
    field :candidate_downlink_mb, :number
    field :candidate_target_ids, list_of(:stable_id)
    field :required_count, :integer, min: 0
    field :required_downlink_mb, :number
    field :satisfied_downlink_mb, :number
    field :selected_activity_ids, list_of(:stable_id)
    field :selected_contact_ids, list_of(:stable_id)
    field :selected_downlink_mb, :number
    field :selected_target_ids, list_of(:stable_id)
    field :target_id, :stable_id
  end

  field :assumptions, :map, required: true

  field :model_limits,
        list_of(
          enum({OrbitalDynamics.CampaignPlanner, :objective_satisfaction_model_limits, []})
        ),
        const:
          {:source, {OrbitalDynamics.CampaignPlanner, :objective_satisfaction_model_limits, []}},
        const_message: "must match objective satisfaction model limits"

  # Transitional bridge (SPEC_GUIDE, "Bridging"): cross-field and replay checks stay in the
  # hand-written validator; primitive field checks are derived above and run first.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.Contracts.CampaignObjectiveReportContracts.validate_objective_satisfaction_report(
        [],
        path,
        artifact
      )
end
