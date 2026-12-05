defmodule OrbitalDynamics.Timeline.OperationalTimelineReportSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "operational_timeline_report.v1",
    family: "operational_timeline_report",
    version: 1,
    nested_contracts: []

  schema_contract_field()
  field :model, :string, required: true, const: "selected_activity_operational_context_summary"
  field :source, :string, required: true
  field :activity_count, :integer, required: true, min: 0
  field :row_count, :integer, required: true, min: 0
  field :contact_count, :integer, required: true, min: 0
  field :command_count, :integer, required: true, min: 0
  field :locked_count, :integer, required: true, min: 0
  field :approved_count, :integer, required: true, min: 0
  field :executed_count, :integer, required: true, min: 0
  field :source_window_lineage_count, :integer, required: true, min: 0

  field :rows,
        list_of(nested(OrbitalDynamics.Planning.ArtifactFragments.OperationalTimelineRows)),
        required: true

  field :assumptions, :map, required: true

  field :model_limits,
        list_of(
          enum(
            {OrbitalDynamics.Contracts.TimelineCapabilityContext, :timeline_report_model_limits,
             []}
          )
        ),
        const:
          {:source,
           {OrbitalDynamics.Contracts.TimelineCapabilityContext, :timeline_report_model_limits,
            []}},
        const_message: "must match timeline report model limits"

  field :valid_activity_count, :integer, min: 0
  field :invalid_activity_input_count, :integer, min: 0
  field :invalid_activity_input_ids, list_of(:stable_id)
  field :terminal_exception_count, :integer, min: 0

  field :activity_status_counts, map_of(integer(min: 0)),
    keys: {OrbitalDynamics.Timeline, :capabilities, [], :activity_statuses}

  field :approval_status_counts, map_of(integer(min: 0)),
    keys: {OrbitalDynamics.Timeline, :capabilities, [], :approval_statuses}

  field :required_operator_action_counts, map_of(integer(min: 0)),
    keys: {OrbitalDynamics.Timeline, :capabilities, [], :required_operator_actions}

  field :cadence_import_status_counts, map_of(integer(min: 0)),
    keys: {OrbitalDynamics.Timeline, :capabilities, [], :cadence_import_statuses}

  field :operational_kind_counts, map_of(integer(min: 0)),
    keys: {OrbitalDynamics.Timeline, :capabilities, [], :operational_kinds}

  field :execution_uncertainty_declared_count, :integer, min: 0
  field :execution_uncertainty_missing_count, :integer, min: 0
  field :dependency_count, :integer, min: 0
  field :dependency_issue_count, :integer, min: 0
  field :exclusivity_count, :integer, min: 0
  field :exclusivity_issue_count, :integer, min: 0
  field :timeline_integrity_review_count, :integer, min: 0
  field :timeline_integrity_issue_count, :integer, min: 0
  field :duplicate_timeline_identity_count, :integer, min: 0
  field :duplicate_timeline_identity_activity_count, :integer, min: 0
  field :duplicate_dependency_activity_ids, list_of(:stable_id)
  field :duplicate_dependency_timeline_ids, list_of(:stable_id)
  field :duplicate_exclusivity_activity_ids, list_of(:stable_id)
  field :duplicate_exclusivity_timeline_ids, list_of(:stable_id)

  # Transitional bridge (SPEC_GUIDE, "Bridging"): the cross-field, replay and nested-contract
  # checks still live in the hand-written validator. Primitive field checks are derived above
  # and run first, so this only runs on artifacts that pass them.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.Contracts.OperationalTimelineReportContracts.validate(
        [],
        path,
        artifact,
        OrbitalDynamics.Contracts.TimelineCapabilityContext.timeline_report_model_limits(),
        &OrbitalDynamics.Contracts.OperationalTimelineValidation.validate_row/3
      )
end
