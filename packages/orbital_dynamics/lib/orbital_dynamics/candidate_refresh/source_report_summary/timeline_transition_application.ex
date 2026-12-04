defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.TimelineTransitionApplication do
  @moduledoc false
  # Summarizes the `timeline_transition_application_report.v1` inputs of a candidate
  # refresh.

  alias __MODULE__.Report

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [
      compact_map: 1,
      merge_count_maps: 1,
      normalize_trust_boundaries: 1,
      sum_report_count: 2
    ]

  # Counts of application rows: {summary field, row predicate}. Summary reports
  # carry each count under the same field.
  @outcome_counts [
    {"review_required_count", &Report.review_required?/1},
    {"preserved_source_count", &Report.preserved_source?/1},
    {"recorded_replacement_count", &Report.recorded_replacement?/1},
    {"withheld_review_count", &Report.withheld_review?/1}
  ]

  # Application rows counted by value: {summary field, row field}.
  @outcome_value_counts [
    {"application_status_counts", "application_status"},
    {"transition_decision_counts", "transition_decision"},
    {"required_operator_action_counts", "required_operator_action"}
  ]

  @duplicate_identity_counts [
    {"duplicate_timeline_identity_count", &Report.duplicate_identity?/1},
    {"duplicate_source_timeline_identity_count", &Report.duplicate_source_identity?/1},
    {"duplicate_replacement_timeline_identity_count", &Report.duplicate_replacement_identity?/1}
  ]

  def report_input_summary([]), do: nil

  # Fields are computed in the order the summary has always used, so malformed
  # input raises the same error as before.
  def report_input_summary(sources) do
    reports = Enum.map(sources, fn {_path, report} -> report end)

    source = %{
      "paths" => Enum.map(sources, fn {path, _report} -> path end),
      "contract" => source_contract(reports),
      "count" => length(sources),
      "row_count" => sum_report_count(reports, &Report.source_row_count/1),
      "application_count" => sum_report_count(reports, &Report.application_count/1),
      "trust_boundary_status" => trust_boundary_status(reports),
      "trust_boundaries" => trust_boundaries(reports)
    }

    selected_activity = %{
      "selected_activity_count" => sum_report_count(reports, &Report.selected_activity_count/1),
      "selected_activity_id_counts" =>
        merge_report_counts(reports, &Report.selected_activity_id_counts/1),
      "review_activity_id_counts" =>
        merge_report_counts(reports, &Report.review_activity_id_counts/1),
      "selected_timeline_integrity_review_count" =>
        sum_report_count(reports, &Report.selected_integrity_review_count/1),
      "selected_timeline_integrity_issue_count" =>
        sum_report_count(reports, &Report.selected_integrity_issue_count/1),
      "selected_timeline_integrity_issue_type_counts" =>
        merge_report_counts(reports, &Report.selected_integrity_issue_type_counts/1)
    }

    outcome_counts = count_fields(reports, @outcome_counts)

    outcome_value_counts =
      Map.new(@outcome_value_counts, fn {field, row_field} ->
        {field, merge_report_counts(reports, &Report.value_counts(&1, field, row_field))}
      end)

    duplicate_identity =
      reports
      |> count_fields(@duplicate_identity_counts)
      |> Map.put(
        "duplicate_timeline_identity_scope_counts",
        merge_report_counts(
          reports,
          &Report.value_counts(
            &1,
            "duplicate_timeline_identity_scope_counts",
            "duplicate_timeline_identity_scope"
          )
        )
      )

    source
    |> Map.merge(selected_activity)
    |> Map.merge(outcome_counts)
    |> Map.merge(outcome_value_counts)
    |> Map.merge(duplicate_identity)
    |> compact_map()
  end

  defp count_fields(reports, fields) do
    Map.new(fields, fn {field, row_predicate} ->
      {field, sum_report_count(reports, &Report.count(&1, field, row_predicate))}
    end)
  end

  defp merge_report_counts(reports, report_counts) do
    reports
    |> Enum.map(report_counts)
    |> merge_count_maps()
  end

  defp source_contract(reports) do
    reports
    |> Enum.map(&Report.schema_contract/1)
    |> Enum.filter(&(is_binary(&1) and &1 != ""))
    |> Enum.uniq()
    |> case do
      [contract] -> contract
      [] -> nil
      _contracts -> "timeline_transition_application_report.v1"
    end
  end

  defp trust_boundary_status(reports) do
    case trust_boundaries(reports) do
      [] -> "missing"
      _trust_boundaries -> "declared"
    end
  end

  defp trust_boundaries(reports) do
    reports
    |> Enum.flat_map(&Report.trust_boundaries/1)
    |> normalize_trust_boundaries()
  end
end
