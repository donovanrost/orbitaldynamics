defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineLifecycleState.SourceReportFields do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineLifecycleState.Summary
  alias OrbitalDynamics.CandidateRefresh.SourceReportProjection

  @family "timeline_lifecycle_state_summary"
  @prefix "source_report_timeline_lifecycle_state_"

  @pressure_fields ~w(
    branch_local_timeline_lifecycle_state_pressure branch_local_lifecycle_review_pressure
    branch_local_lifecycle_recordable_pressure branch_local_lifecycle_preservation_pressure
  )

  @count_fields ~w(
    planned_activity_count realized_activity_count recordable_count preserved_count
    review_required_count duplicate_timeline_identity_count invalid_activity_input_count
    transition_application_provenance_count
  )

  @count_map_fields ~w(
    source_summary_model_counts source_summary_schema_contract_counts
    transition_decision_counts required_operator_action_counts import_action_counts
    planned_status_category_counts realized_status_category_counts
    planned_approval_category_counts realized_approval_category_counts
    status_transition_category_counts approval_transition_category_counts
    transition_application_provenance_helper_counts
    transition_application_provenance_category_counts
    transition_application_provenance_operator_action_reason_counts
  )

  @string_list_fields ~w(
    invalid_activity_input_ids recordable_timeline_ids preserved_timeline_ids
    review_timeline_ids review_activity_ids
  )

  @string_list_map_fields ~w(
    review_timeline_ids_by_required_operator_action
    review_timeline_ids_by_status_transition_category
    review_timeline_ids_by_approval_transition_category
  )

  @summary_fields [
                    {"contract", :field, "contract"},
                    {"count", :identity_count, "count"},
                    {"row_count", :identity_count, "row_count"},
                    {"paths", :identity_field, "paths"},
                    {"review_routing", :field, "review_routing"}
                  ] ++
                    Enum.map(@count_fields, &{&1, :count, &1}) ++
                    Enum.map(@count_map_fields, &{&1, :merge_count_maps, &1}) ++
                    Enum.map(@string_list_fields, &{&1, :merge_string_lists, &1}) ++
                    Enum.map(@string_list_map_fields, &{&1, :merge_string_list_maps, &1})

  def source_report_fields(source_reports) do
    summary =
      source_reports
      |> Map.get(@family, %{})
      |> Summary.summary(
        "candidate_refresh.source_report_provenance.timeline_lifecycle_state_summary",
        "timeline_lifecycle_state_source_report_provenance_only"
      )

    Map.new(@pressure_fields, &{@prefix <> &1, Map.get(summary, &1)})
    |> Map.merge(
      SourceReportProjection.project(source_reports, @family, @prefix, @summary_fields)
    )
  end
end
