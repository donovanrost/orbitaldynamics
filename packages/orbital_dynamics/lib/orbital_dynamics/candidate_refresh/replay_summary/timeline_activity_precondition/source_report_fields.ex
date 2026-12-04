defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineActivityPrecondition.SourceReportFields do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineActivityPrecondition.Summary
  alias OrbitalDynamics.CandidateRefresh.SourceReportProjection

  @family "timeline_activity_precondition_summary"
  @prefix "source_report_timeline_activity_precondition_"

  # {output suffix, replay summary field}
  @pressure_fields [
    {"branch_local_timeline_activity_precondition_pressure",
     "branch_local_timeline_activity_precondition_pressure"},
    {"branch_local_review_pressure", "branch_local_activity_precondition_review_pressure"},
    {"branch_local_dependency_pressure",
     "branch_local_activity_precondition_dependency_pressure"},
    {"branch_local_exclusivity_pressure",
     "branch_local_activity_precondition_exclusivity_pressure"},
    {"branch_local_invalid_input_pressure",
     "branch_local_activity_precondition_invalid_input_pressure"},
    {"branch_local_routing_pressure", "branch_local_activity_precondition_routing_pressure"}
  ]

  @count_fields ~w(blocked_precondition_count review_precondition_count invalid_activity_input_count)

  @count_map_fields ~w(
    source_summary_model_counts source_summary_schema_contract_counts
    blocked_precondition_type_counts review_precondition_type_counts
    invalid_activity_input_reason_counts activity_id_counts timeline_id_counts
    dependency_activity_id_counts dependency_timeline_id_counts
    exclusive_with_activity_id_counts exclusive_with_timeline_id_counts
    duplicate_dependency_activity_id_counts duplicate_dependency_timeline_id_counts
    duplicate_exclusivity_activity_id_counts duplicate_exclusivity_timeline_id_counts
    allow_overlap_counts
  )

  @summary_fields [
                    {"contract", :field, "contract"},
                    {"count", :identity_count, "count"},
                    {"row_count", :identity_count, "row_count"},
                    {"paths", :identity_field, "paths"},
                    {"status_counts", :merge_count_maps, "precondition_status_counts"}
                  ] ++
                    Enum.map(@count_fields, &{&1, :count, &1}) ++
                    Enum.map(@count_map_fields, &{&1, :merge_count_maps, &1})

  def source_report_fields(source_reports) do
    summary =
      source_reports
      |> Map.get(@family, %{})
      |> Summary.summary(
        "candidate_refresh.source_report_provenance.timeline_activity_precondition_summary",
        "timeline_activity_precondition_summary_source_report_provenance_only"
      )

    Map.new(@pressure_fields, fn {suffix, field} ->
      {@prefix <> suffix, Map.get(summary, field)}
    end)
    |> Map.merge(
      SourceReportProjection.project(source_reports, @family, @prefix, @summary_fields)
    )
    |> Map.put(
      @prefix <> "invalid_activity_input_reasons",
      merge_string_lists(source_reports, "invalid_activity_input_reasons")
    )
  end

  # Unlike the engine's `:merge_string_lists`, drops values that stringify to "".
  defp merge_string_lists(source_reports, field) do
    source_reports
    |> Map.take([@family])
    |> Map.values()
    |> Enum.flat_map(&List.wrap(Map.get(&1, field)))
    |> Enum.reject(&is_nil/1)
    |> Enum.map(&to_string/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.uniq()
    |> Enum.sort()
    |> case do
      [] -> nil
      values -> values
    end
  end
end
