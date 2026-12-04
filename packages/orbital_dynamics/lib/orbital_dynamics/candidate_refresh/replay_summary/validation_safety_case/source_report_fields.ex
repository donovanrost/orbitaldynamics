defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.ValidationSafetyCase.SourceReportFields do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.ValidationSafetyCase.Summary
  alias OrbitalDynamics.CandidateRefresh.SourceReportProjection
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.InputProvenance

  @family "validation_safety_case_summary"
  @prefix "source_report_validation_safety_case_"

  # Output suffixes, equal to the replay-summary pressure field names.
  @pressure_fields ~w(
    branch_local_review_pressure branch_local_blocking_pressure branch_local_schema_pressure
    branch_local_fixture_pressure
  )

  @summary_fields [
    {"contract", :field, "contract"},
    {"count", :identity_count, "count"},
    {"row_count", :identity_count, "row_count"},
    {"paths", :identity_field, "paths"},
    {"status_counts", :merge_count_maps, "status_counts"},
    {"evidence_status_counts", :merge_count_maps, "evidence_status_counts"},
    {"input_contract_counts", :merge_count_maps, "input_contract_counts"},
    {"evidence_refs_by_status", :merge_string_list_maps, "evidence_refs_by_status"},
    {"evidence_refs_by_contract", :merge_string_list_maps, "evidence_refs_by_contract"},
    {"model_accepted_count", :count, "model_accepted_count"},
    {"model_review_required_count", :count, "model_review_required_count"},
    {"model_blocked_count", :count, "model_blocked_count"},
    {"unknown_model_count", :count, "unknown_model_count"},
    {"readiness_review_required_count", :count, "readiness_review_required_count"},
    {"readiness_blocked_count", :count, "readiness_blocked_count"},
    {"ready_for_import_count", :count, "ready_for_import_count"},
    {"quality_gate_review_count", :count, "quality_gate_review_count"},
    {"quality_gate_blocked_count", :count, "quality_gate_blocked_count"},
    {"schema_error_count", :count, "schema_error_count"},
    {"schema_warning_count", :count, "schema_warning_count"},
    {"schema_validation_report_count", :count, "schema_validation_report_count"},
    {"schema_validation_failed_report_count", :count, "schema_validation_failed_report_count"},
    {"fixture_passed_count", :count, "fixture_passed_count"},
    {"fixture_failed_count", :count, "fixture_failed_count"}
  ]

  # Evidence counts are only reported when the family summary carries one of their sources.
  @evidence_count_sources ~w(
    row_count evidence_count evidence_status_counts evidence_refs_by_status
    evidence_refs_by_contract input_contract_counts
  )
  @evidence_status_sources ~w(evidence_status_counts evidence_refs_by_status)

  def source_report_summary_fields(refresh_or_artifact, source_reports) do
    safety_case_summary =
      SourceReportSummary.branch_family(refresh_or_artifact, @family, &InputProvenance.build/1) ||
        Map.get(source_reports, @family, %{})

    pressure = Summary.pressure_fields(safety_case_summary)

    @pressure_fields
    |> Map.new(&{@prefix <> &1, Map.get(pressure, &1)})
    |> Map.merge(
      SourceReportProjection.project(source_reports, @family, @prefix, @summary_fields)
    )
    |> Map.merge(evidence_fields(Map.get(source_reports, @family)))
  end

  defp evidence_fields(summary) do
    Summary.evidence_status_fields()
    |> Map.new(fn {field, status} ->
      {@prefix <> field,
       when_sourced(
         summary,
         [field | @evidence_status_sources],
         &Summary.evidence_status_count(&1, status, field)
       )}
    end)
    |> Map.put(
      @prefix <> "evidence_count",
      when_sourced(summary, @evidence_count_sources, &Summary.evidence_count(&1, "row_count"))
    )
  end

  defp when_sourced(%{} = summary, sources, count) do
    if Enum.any?(sources, &Map.has_key?(summary, &1)), do: count.(summary)
  end

  defp when_sourced(_summary, _sources, _count), do: nil
end
