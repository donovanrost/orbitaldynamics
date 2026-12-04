defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.ModelAcceptance.SourceReportFields do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.ModelAcceptance
  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.ModelAcceptance.Summary
  alias OrbitalDynamics.CandidateRefresh.SourceReportProjection

  @family "model_acceptance_report"
  @prefix "source_report_model_acceptance_"

  @summary_fields [
    {"contract", :field, "contract"},
    {"count", :identity_count, "count"},
    {"row_count", :identity_count, "row_count"},
    {"paths", :identity_field, "paths"},
    {"record_count", :count, "record_count"},
    {"model_count", :count, "model_count"},
    {"accepted_count", :count, "accepted_count"},
    {"review_required_count", :count, "review_required_count"},
    {"blocked_count", :count, "blocked_count"},
    {"unknown_model_count", :count, "unknown_model_count"},
    {"intended_use_counts", :merge_count_maps, "intended_use_counts"},
    {"status_counts", :merge_count_maps, "status_counts"},
    {"validation_level_counts", :merge_count_maps, "validation_level_counts"},
    {"model_ids_by_status", :merge_string_list_maps, "model_ids_by_status"},
    {"model_ids_by_validation_level", :merge_string_list_maps, "model_ids_by_validation_level"},
    {"model_ids_by_intended_use", :merge_string_list_maps, "model_ids_by_intended_use"}
  ]

  def source_report_summary_fields(refresh_or_artifact, source_reports) do
    {model_acceptance_summary, _summary_source, _replay_scope} =
      ModelAcceptance.source_summary(refresh_or_artifact, fn ->
        Map.get(source_reports, @family, %{})
      end)

    model_acceptance_summary
    |> Summary.pressure_fields()
    |> Map.new(fn {field, pressure} -> {@prefix <> field, pressure} end)
    |> Map.merge(
      SourceReportProjection.project(source_reports, @family, @prefix, @summary_fields)
    )
  end
end
