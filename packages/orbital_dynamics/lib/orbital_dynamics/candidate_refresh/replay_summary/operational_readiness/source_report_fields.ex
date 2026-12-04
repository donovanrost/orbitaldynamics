defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.OperationalReadiness.SourceReportFields do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.OperationalReadiness.Summary
  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelinePublicationContext
  alias OrbitalDynamics.CandidateRefresh.SourceReportProjection
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.InputProvenance

  @family "operational_readiness_report"
  @prefix "source_report_operational_readiness_"

  @pressure_fields ~w(
    branch_local_review_pressure branch_local_import_pressure
    branch_local_execution_boundary_pressure branch_local_resource_pressure
  )

  @timeline_publication_pressure_fields ~w(
    branch_local_timeline_publication_pressure
    branch_local_timeline_publication_dependency_pressure
    branch_local_timeline_publication_changed_field_pressure
    branch_local_timeline_publication_invalidation_pressure
    branch_local_timeline_publication_review_pressure
  )

  @count_fields ~w(
    gate_count passed_gate_count review_gate_count analysis_gate_count blocked_gate_count
    ready_for_import_count manifest_review_required_count blocked_import_count
    missing_import_count invalid_cadence_import_count review_required_count
    current_freshness_count stale_freshness_count unknown_freshness_count
    schema_validation_pass_count schema_validation_fail_count schema_validation_error_count
    schema_validation_warning_count schema_validation_remediation_count
    adapter_trust_boundary_declared_count adapter_trust_boundary_missing_count
    adapter_trust_boundary_untrusted_count resource_availability_pressure_count
  )

  @count_map_fields ~w(
    readiness_level_counts import_classification_counts status_counts analysis_mode_counts
    freshness_status_counts schema_validation_status_counts import_status_counts
    cadence_import_status_counts adapter_boundary_status_counts
    resource_availability_reason_counts station_availability_reason_counts
    resource_blocking_dimension_counts review_type_counts import_action_counts
    source_review_type_counts
  )

  @string_list_fields ~w(
    resource_availability_reason_ids station_availability_reason_ids
    unavailable_resource_reason_ids
  )

  @summary_fields [
                    {"contract", :field, "contract"},
                    {"count", :identity_count, "count"},
                    {"row_count", :identity_count, "row_count"},
                    {"paths", :identity_field, "paths"}
                  ] ++
                    Enum.map(@count_fields, &{&1, :count, &1}) ++
                    Enum.map(@count_map_fields, &{&1, :merge_count_maps, &1}) ++
                    Enum.map(@string_list_fields, &{&1, :merge_string_lists, &1})

  def source_report_summary_fields(refresh_or_artifact, source_reports) do
    readiness_summary =
      SourceReportSummary.branch_family(refresh_or_artifact, @family, &InputProvenance.build/1) ||
        Map.get(source_reports, @family, %{})

    pressure = Summary.pressure_fields(readiness_summary)
    timeline_publication = TimelinePublicationContext.fields(readiness_summary, true)

    Map.new(@pressure_fields, &{@prefix <> &1, Map.get(pressure, &1)})
    |> Map.merge(
      Map.new(
        @timeline_publication_pressure_fields,
        &{@prefix <> &1, Map.get(timeline_publication, &1)}
      )
    )
    |> Map.merge(
      SourceReportProjection.project(source_reports, @family, @prefix, @summary_fields)
    )
  end
end
