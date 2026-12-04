defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.CommandManeuverReview do
  @moduledoc false
  # Summarizes the `command_window_report.v1` and `maneuver_review_report.v1` inputs of
  # a candidate refresh, and describes one such report as an operational feedback
  # source.

  alias __MODULE__.Report
  alias OrbitalDynamics.CandidateRefresh.OperationalFeedback

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [compact_map: 1, merge_count_maps: 1, merge_string_list_maps: 1, sum_report_count: 2]

  def command_window_report_input_summary([]), do: nil

  # Fields are computed in the order the summaries have always used, so malformed input
  # raises the same error as before.
  def command_window_report_input_summary(sources) do
    reports = Enum.map(sources, fn {_path, report} -> report end)
    trust_boundaries = OperationalFeedback.source_command_window_trust_boundaries(reports)

    %{
      "paths" => Enum.map(sources, fn {path, _report} -> path end),
      "contract" => "command_window_report.v1",
      "count" => length(sources),
      "row_count" => sum_report_count(reports, &Report.row_count/1),
      "command_feedback_count" => sum_report_count(reports, &Report.command_feedback_count/1),
      "input_keys" =>
        Report.input_keys(reports, &OperationalFeedback.command_window_report_feedback/1),
      "required_operator_action_counts" =>
        merge_report_counts(reports, &Report.required_operator_action_counts/1),
      "trust_boundary_status" => trust_boundary_status(trust_boundaries),
      "trust_boundaries" => trust_boundaries
    }
    |> Map.merge(direction_fields(reports))
    |> compact_map()
  end

  def maneuver_review_report_input_summary([]), do: nil

  def maneuver_review_report_input_summary(sources) do
    reports = Enum.map(sources, fn {_path, report} -> report end)
    trust_boundaries = OperationalFeedback.source_maneuver_review_trust_boundaries(reports)

    source_fields = %{
      "paths" => Enum.map(sources, fn {path, _report} -> path end),
      "contract" => "maneuver_review_report.v1",
      "count" => length(sources),
      "trust_boundary_status" => trust_boundary_status(trust_boundaries),
      "trust_boundaries" => trust_boundaries
    }

    feedback_fields = %{
      "row_count" => sum_report_count(reports, &Report.row_count/1),
      "maneuver_success_feedback_count" =>
        sum_report_count(reports, &Report.maneuver_success_feedback_count/1),
      "execution_uncertainty_declared_count" =>
        sum_report_count(reports, &Report.execution_uncertainty_count(&1, "declared")),
      "execution_uncertainty_missing_count" =>
        sum_report_count(reports, &Report.execution_uncertainty_count(&1, "missing")),
      "input_keys" =>
        Report.input_keys(reports, &OperationalFeedback.maneuver_review_report_feedback/1),
      "maneuver_id_counts" => merge_report_counts(reports, &Report.maneuver_id_counts/1),
      "required_operator_action_counts" =>
        merge_report_counts(reports, &Report.required_operator_action_counts/1)
    }

    source_fields
    |> Map.merge(feedback_fields)
    |> compact_map()
  end

  def command_window_report_source(%{} = report) do
    rows = Map.get(report, "rows", [])
    trust_boundaries = OperationalFeedback.source_command_window_trust_boundaries([report])

    %{
      "source" => "command_window_report.rows",
      "source_report_contract" => Map.get(report, "schema_contract", "command_window_report.v1"),
      "source_report_count" => 1,
      "source_report_row_count" => length(rows),
      "source_command_feedback_count" => Report.command_feedback_count(report),
      "input_keys" =>
        Report.input_keys([report], &OperationalFeedback.command_window_report_feedback/1),
      "trust_boundary_status" => trust_boundary_status(trust_boundaries),
      "trust_boundaries" => trust_boundaries,
      "source_required_operator_action_counts" => Report.required_operator_action_counts(report)
    }
    |> compact_map()
  end

  def maneuver_review_report_source(%{} = report) do
    rows = Map.get(report, "rows", [])
    trust_boundaries = OperationalFeedback.source_maneuver_review_trust_boundaries([report])

    %{
      "source" => "maneuver_review_report.rows",
      "source_report_contract" => Map.get(report, "schema_contract", "maneuver_review_report.v1"),
      "source_report_count" => 1,
      "source_report_row_count" => length(rows),
      "source_maneuver_success_feedback_count" => Report.maneuver_success_feedback_count(report),
      "source_execution_uncertainty_declared_count" =>
        Report.execution_uncertainty_count(report, "declared"),
      "source_execution_uncertainty_missing_count" =>
        Report.execution_uncertainty_count(report, "missing"),
      "input_keys" =>
        Report.input_keys([report], &OperationalFeedback.maneuver_review_report_feedback/1),
      "trust_boundary_status" => trust_boundary_status(trust_boundaries),
      "trust_boundaries" => trust_boundaries,
      "source_required_operator_action_counts" => Report.required_operator_action_counts(report)
    }
    |> compact_map()
  end

  # Routes per direction: the activities and command windows the rows route.
  defp direction_fields(reports) do
    direction_counts = merge_report_counts(reports, &Report.direction_counts/1)

    activity_ids_by_direction =
      reports |> Enum.map(&Report.activity_ids_by_direction/1) |> merge_string_list_maps()

    window_ids_by_direction =
      reports |> Enum.map(&Report.window_ids_by_direction/1) |> merge_string_list_maps()

    %{
      "direction_counts" => direction_counts,
      "activity_ids_by_direction" => activity_ids_by_direction,
      "window_ids_by_direction" => window_ids_by_direction,
      "direction_routing" =>
        direction_routing(direction_counts, activity_ids_by_direction, window_ids_by_direction)
    }
  end

  defp direction_routing(direction_counts, activity_ids, window_ids) do
    direction_counts = map_or_empty(direction_counts)
    activity_ids = map_or_empty(activity_ids)
    window_ids = map_or_empty(window_ids)

    [direction_counts, activity_ids, window_ids]
    |> Enum.map(&Map.keys/1)
    |> List.flatten()
    |> Enum.map(&to_string/1)
    |> Enum.uniq()
    |> Enum.sort()
    |> Map.new(fn direction ->
      route =
        compact_map(%{
          "activity_count" => Map.get(direction_counts, direction),
          "activity_ids" => Map.get(activity_ids, direction, []),
          "window_ids" => Map.get(window_ids, direction, [])
        })

      {direction, route}
    end)
    |> case do
      routes when map_size(routes) == 0 -> nil
      routes -> routes
    end
  end

  defp merge_report_counts(reports, counts_fun),
    do: reports |> Enum.map(counts_fun) |> merge_count_maps()

  defp trust_boundary_status([]), do: "missing"
  defp trust_boundary_status(_trust_boundaries), do: "declared"

  defp map_or_empty(%{} = map), do: map
  defp map_or_empty(_map), do: %{}
end
