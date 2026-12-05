defmodule OrbitalDynamics.ManeuverReview.ReportSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "maneuver_review_report.v1",
    family: "maneuver_review_report",
    version: 1,
    json_boundary: true,
    nested_contracts: ["maneuver_recommendation.v1"]

  schema_contract_field()
  field :model, :string, required: true, const: "artifact_only_maneuver_review_report"
  field :source, :string, required: true
  field :maneuver_count, :integer, required: true, min: 0
  field :review_required_count, :integer, required: true, min: 0
  field :total_delta_v_km_s, :number, required: true
  field :rows, list_of(nested(OrbitalDynamics.ManeuverReview.ReportSpec.Rows)), required: true
  field :assumptions, :map, required: true
  field :approval_status_counts, :map
  field :execution_uncertainty_declared_count, :integer, min: 0
  field :execution_uncertainty_missing_count, :integer, min: 0
  field :invalid_maneuver_recommendation_count, :integer, min: 0
  field :invalid_maneuver_recommendation_ids, list_of(:stable_id)

  field :model_limits,
        list_of(
          enum(
            {OrbitalDynamics.Contracts.ManeuverReviewCapabilityContext,
             :maneuver_review_report_model_limits, []}
          )
        ),
        const:
          {:source,
           {OrbitalDynamics.Contracts.ManeuverReviewCapabilityContext,
            :maneuver_review_report_model_limits, []}},
        const_message: "must match maneuver review report model limits"

  field :required_operator_action_counts, :map
  field :source_artifact_id, :stable_id

  # Transitional bridge (SPEC_GUIDE, "Bridging"): the cross-field, replay and nested-contract
  # checks still live in the hand-written validator. Primitive field checks are derived above
  # and run first, so this only runs on artifacts that pass them.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.Contracts.ManeuverReviewReportContracts.validate(
        [],
        path,
        artifact,
        OrbitalDynamics.Contracts.ManeuverReviewCapabilityContext.maneuver_review_report_model_limits()
      )
end
