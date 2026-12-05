defmodule OrbitalDynamics.TimelineFeedback.ReportSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "timeline_feedback_report.v1",
    family: "timeline_feedback_report",
    version: 1,
    nested_contracts: ["realized_activity.v1", "operator_review_package.v1"]

  schema_contract_field()
  field :model, :string, required: true, const: "planned_vs_realized_activity_reconciliation"
  field :planned_count, :integer, required: true, min: 0
  field :realized_count, :integer, required: true, min: 0
  field :row_count, :integer, required: true, min: 0

  field :status_counts, map_of(integer(min: 0)),
    required: true,
    keys: {OrbitalDynamics.TimelineFeedback, :capabilities, [], :report_statuses}

  field :rows, list_of(nested(OrbitalDynamics.TimelineFeedback.ReportSpec.Rows)), required: true
  field :assumptions, :map, required: true
  field :ambiguous_timeline_feedback_count, :integer, min: 0
  field :ambiguous_timeline_match_count, :integer, min: 0
  field :cadence_import_manifest, :map

  field :cadence_import_status_counts, map_of(integer(min: 0)),
    keys: {OrbitalDynamics.OperatorReview, :capabilities, [], :cadence_import_statuses}

  field :duplicate_realized_feedback_count, :integer, min: 0
  field :duplicate_realized_match_count, :integer, min: 0
  field :execution_uncertainty_declared_count, :integer, min: 0
  field :execution_uncertainty_missing_count, :integer, min: 0

  field :feedback_kind_counts, map_of(integer(min: 0)),
    keys: {OrbitalDynamics.TimelineFeedback, :capabilities, [], :feedback_kinds}

  field :match_strategy_counts, map_of(integer(min: 0)),
    keys: {OrbitalDynamics.TimelineFeedback, :capabilities, [], :match_strategies}

  field :model_limits,
        list_of(
          enum(
            {OrbitalDynamics.Contracts.TimelineCapabilityContext,
             :timeline_feedback_report_model_limits, []}
          )
        ),
        const:
          {:source,
           {OrbitalDynamics.Contracts.TimelineCapabilityContext,
            :timeline_feedback_report_model_limits, []}},
        const_message: "must match timeline feedback report model limits"

  field :operational_feedback,
        nested(OrbitalDynamics.TimelineFeedback.ReportSpec.OperationalFeedback)

  field :operational_feedback_excluded_count, :integer, min: 0

  field :operational_feedback_provenance, :object do
    field :explicit_request_override, :boolean
    field :input_keys, list_of(:string)
    field :merge_order, list_of(:string)
    field :model, :string, const: "timeline_feedback_report_rows_to_operational_feedback"
    field :source_count, :integer, min: 0

    field :sources, list_of(:object) do
      field :feedback_trust_boundaries, map_of(map_of(list_of(:string)))
      field :feedback_weight_sources, list_of(:string)
      field :input_keys, list_of(:string)
      field :realized_activity_count, :integer, min: 0
      field :source, :string
      field :source_cadence_import_status_counts, map_of(integer(min: 0))
      field :source_feedback_kind_counts, map_of(integer(min: 0))
      field :source_match_strategy_counts, map_of(integer(min: 0))
      field :source_operational_feedback_excluded_count, :integer, min: 0
      field :source_planned_protection_decision_counts, map_of(integer(min: 0))
      field :source_realized_source_quality_counts, map_of(integer(min: 0))
      field :source_report_contract, :string, const: "timeline_feedback_report.v1"
      field :source_report_count, :integer, min: 0
      field :source_report_row_count, :integer, min: 0
      field :source_report_status_counts, map_of(integer(min: 0))
      field :trust_boundaries, list_of(:string)
      field :trust_boundary_status, :string
      field :weighted_feedback_row_count, :integer, min: 0
    end
  end

  field :operator_review_package, :map

  field :planned_protection_decision_counts, map_of(integer(min: 0)),
    keys: {OrbitalDynamics.TimelineFeedback, :capabilities, [], :planned_protection_decisions}

  # Transitional bridge (SPEC_GUIDE, "Bridging"): the cross-field and replay checks still live in
  # the hand-written validator. Primitive field checks are derived above and run first, so this
  # only runs on artifacts that pass them.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.Contracts.TimelineFeedbackReportValidation.validate_semantics(
        [],
        path,
        artifact
      )
end
