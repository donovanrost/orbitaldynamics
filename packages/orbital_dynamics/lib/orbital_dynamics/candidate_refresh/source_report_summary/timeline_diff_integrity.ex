defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.TimelineDiffIntegrity do
  @moduledoc false
  # Summarizes the `timeline_diff_report.v1` and `timeline_integrity_report.v1`
  # inputs of a candidate refresh, and the per-report source fields operational
  # feedback records for timeline diff reports.

  alias __MODULE__.IntegrityReport
  alias __MODULE__.TimelineDiffReport
  alias OrbitalDynamics.CandidateRefresh.OperationalFeedback

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [
      compact_map: 1,
      merge_count_maps: 1,
      normalize_trust_boundaries: 1,
      sum_report_count: 2
    ]

  # Changed-row counts as {summary field, change}; a timeline diff report's source
  # fields carry them with a "source_" prefix.
  @changed_counts [
    {"changed_downlink_shortfall_count", :changed_downlink_shortfall},
    {"changed_contact_feedback_count", :changed_contact_feedback},
    {"changed_observation_count", :changed_observation},
    {"changed_observation_quality_feedback_count", :changed_observation_quality_feedback},
    {"changed_command_feedback_count", :changed_command_feedback},
    {"changed_maneuver_feedback_count", :changed_maneuver_feedback}
  ]

  # Integrity value counts as {summary and report field, row field}.
  @integrity_value_counts [
    {"timeline_integrity_status_counts", "timeline_integrity_status"},
    {"required_operator_action_counts", "required_operator_action"},
    {"operator_action_reason_counts", "operator_action_reason"}
  ]

  # Review id counts as {summary field, fields naming the id}, counted once per row.
  @review_id_counts [
    {"review_activity_id_counts", ["review_activity_ids", "activity_id"]},
    {"review_timeline_id_counts", ["review_timeline_ids", "timeline_id"]}
  ]

  # Integrity issue ids: `<id>_counts` counts the values named under `<id>s` and `<id>`.
  @issue_ids [
    "missing_dependency_activity_id",
    "missing_dependency_timeline_id",
    "self_dependency_activity_id",
    "self_dependency_timeline_id",
    "dependency_cycle_activity_id",
    "dependency_cycle_timeline_id",
    "dependency_order_violation_activity_id",
    "dependency_order_violation_timeline_id",
    "exclusivity_violation_activity_id",
    "exclusivity_violation_timeline_id",
    "exclusivity_violation_group"
  ]

  def timeline_diff_report_input_summary([]), do: nil

  # Fields are computed in the order the summaries have always used, so malformed
  # input raises the same error as before.
  def timeline_diff_report_input_summary(sources) do
    reports = Enum.map(sources, fn {_path, report} -> report end)

    %{
      "paths" => Enum.map(sources, fn {path, _report} -> path end),
      "contract" => timeline_diff_contract(reports),
      "count" => length(sources),
      "diff_status_counts" =>
        merge_counts(reports, &TimelineDiffReport.status_counts(&1, "diff_status")),
      "required_operator_action_counts" =>
        merge_counts(reports, &TimelineDiffReport.status_counts(&1, "required_operator_action")),
      "trust_boundary_status" => reports |> timeline_diff_trust_boundaries() |> status(),
      "trust_boundaries" => timeline_diff_trust_boundaries(reports),
      "source_activity_id_counts" =>
        merge_counts(reports, &TimelineDiffReport.activity_id_counts(&1, :source)),
      "replacement_activity_id_counts" =>
        merge_counts(reports, &TimelineDiffReport.activity_id_counts(&1, :replacement)),
      "duplicate_timeline_identity_scope_counts" =>
        merge_counts(reports, &TimelineDiffReport.duplicate_identity_scope_counts/1),
      "duplicate_timeline_identity_count" =>
        sum_report_count(reports, &TimelineDiffReport.duplicate_identity_count/1),
      "duplicate_source_timeline_identity_count" =>
        sum_report_count(reports, &TimelineDiffReport.duplicate_identity_count(&1, "source")),
      "duplicate_replacement_timeline_identity_count" =>
        sum_report_count(
          reports,
          &TimelineDiffReport.duplicate_identity_count(&1, "replacement")
        ),
      "row_count" => sum_report_count(reports, &TimelineDiffReport.row_count/1),
      "removed_downlink_count" =>
        sum_report_count(reports, &TimelineDiffReport.change_count(&1, :removed_downlink)),
      "removed_observation_count" =>
        sum_report_count(reports, &TimelineDiffReport.change_count(&1, :removed_observation))
    }
    |> Map.merge(
      Map.new(@changed_counts, fn {field, change} ->
        {field, sum_report_count(reports, &TimelineDiffReport.change_count(&1, change))}
      end)
    )
    |> compact_map()
  end

  def timeline_diff_report_source(%{} = report) do
    trust_boundaries = timeline_diff_trust_boundaries(report)

    base = %{
      "source" => "timeline_diff_report.rows",
      "source_report_contract" => Map.get(report, "schema_contract", "timeline_diff_report.v1"),
      "source_report_count" => 1,
      "source_report_row_count" => TimelineDiffReport.row_count(report),
      "input_keys" =>
        report
        |> OperationalFeedback.timeline_diff_report_feedback()
        |> OperationalFeedback.data_keys(),
      "trust_boundary_status" => status(trust_boundaries),
      "trust_boundaries" => trust_boundaries
    }

    counts = %{
      "source_activity_id_counts" => TimelineDiffReport.activity_id_counts(report, :source),
      "replacement_activity_id_counts" =>
        TimelineDiffReport.activity_id_counts(report, :replacement),
      "source_removed_downlink_count" =>
        TimelineDiffReport.change_count(report, :removed_downlink),
      "source_removed_observation_count" =>
        TimelineDiffReport.change_count(report, :removed_observation)
    }

    changed_counts =
      Map.new(@changed_counts, fn {field, change} ->
        {"source_" <> field, TimelineDiffReport.change_count(report, change)}
      end)

    statuses = %{
      "source_diff_status_counts" =>
        TimelineDiffReport.source_status_counts(report, "diff_status_counts", "diff_status"),
      "source_required_operator_action_counts" =>
        TimelineDiffReport.source_status_counts(
          report,
          "required_operator_action_counts",
          "required_operator_action"
        )
    }

    [base, counts, changed_counts, statuses]
    |> Enum.reduce(&Map.merge(&2, &1))
    |> compact_map()
  end

  def integrity_report_input_summary([]), do: nil

  def integrity_report_input_summary(sources) do
    reports = Enum.map(sources, fn {_path, report} -> report end)

    %{
      "paths" => Enum.map(sources, fn {path, _report} -> path end),
      "contract" => "timeline_integrity_report.v1",
      "count" => length(sources),
      "trust_boundary_status" => reports |> integrity_trust_boundaries() |> status(),
      "trust_boundaries" => integrity_trust_boundaries(reports),
      "row_count" => sum_report_count(reports, &IntegrityReport.row_count/1),
      "timeline_integrity_review_count" =>
        sum_report_count(reports, &IntegrityReport.review_count/1)
    }
    |> Map.merge(
      Map.new(@integrity_value_counts, fn {field, row_field} ->
        {field, merge_counts(reports, &IntegrityReport.value_counts(&1, field, row_field))}
      end)
    )
    |> Map.merge(%{
      "timeline_integrity_issue_count" =>
        sum_report_count(reports, &IntegrityReport.issue_count/1),
      "dependency_issue_count" =>
        sum_report_count(reports, &IntegrityReport.issue_class_count(&1, :dependency)),
      "exclusivity_issue_count" =>
        sum_report_count(reports, &IntegrityReport.issue_class_count(&1, :exclusivity)),
      "timeline_integrity_issue_type_counts" =>
        merge_counts(reports, &IntegrityReport.issue_type_counts/1)
    })
    |> Map.merge(
      Map.new(@review_id_counts, fn {field, id_fields} ->
        {field, merge_counts(reports, &IntegrityReport.unique_id_counts(&1, id_fields))}
      end)
    )
    |> Map.merge(
      Map.new(@issue_ids, fn id ->
        {id <> "_counts", merge_counts(reports, &IntegrityReport.id_counts(&1, [id <> "s", id]))}
      end)
    )
    |> compact_map()
  end

  # One declared contract is reported as is; several collapse to the family contract.
  defp timeline_diff_contract(reports) do
    reports
    |> Enum.map(&TimelineDiffReport.contract/1)
    |> Enum.filter(&(is_binary(&1) and &1 != ""))
    |> Enum.uniq()
    |> case do
      [contract] -> contract
      [] -> nil
      _contracts -> "timeline_diff_report.v1"
    end
  end

  defp timeline_diff_trust_boundaries(reports_or_report),
    do: OperationalFeedback.source_timeline_diff_trust_boundaries(reports_or_report)

  defp integrity_trust_boundaries(reports) do
    reports
    |> Enum.flat_map(&IntegrityReport.trust_boundaries/1)
    |> normalize_trust_boundaries()
  end

  defp status([]), do: "missing"
  defp status(_trust_boundaries), do: "declared"

  defp merge_counts(reports, counts), do: reports |> Enum.map(counts) |> merge_count_maps()
end
