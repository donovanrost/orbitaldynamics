defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.CommandManeuverReview.Report do
  @moduledoc false
  # Reads values out of one `command_window_report.v1` or `maneuver_review_report.v1`
  # input: its feedback rows and the directions its activities and windows route.

  alias OrbitalDynamics.CandidateRefresh.OperationalFeedback
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.EncodedValue
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.NumericValue
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [count_source_report_values: 1, sorted_string_values: 1]

  @direction_aliases %{
    "cmd" => "command",
    "commanding" => "command",
    "commands" => "command",
    "sband_command" => "command",
    "s_band_command" => "command",
    "uplink" => "uplink",
    "up" => "uplink",
    "up_link" => "uplink",
    "dl" => "downlink",
    "down" => "downlink",
    "downlinking" => "downlink",
    "downlink" => "downlink",
    "down_link" => "downlink",
    "tracking" => "tracking",
    "track" => "tracking",
    "track_ing" => "tracking",
    "tracking_pass" => "tracking",
    "health" => "health_check",
    "health_check" => "health_check",
    "healthcheck" => "health_check",
    "health_check_window" => "health_check",
    "contact" => "contact"
  }

  @window_type_directions %{
    "command_window" => "command",
    "uplink_window" => "uplink",
    "tracking_window" => "tracking",
    "health_check_window" => "health_check"
  }

  ## Feedback rows

  def row_count(report), do: report |> Map.get("rows", []) |> length()

  def command_feedback_count(report),
    do: report |> rows() |> Enum.count(&OperationalFeedback.command_window_feedback_row?/1)

  def maneuver_success_feedback_count(report) do
    report
    |> rows()
    |> Enum.count(&OperationalFeedback.maneuver_review_success_feedback_row?/1)
  end

  def execution_uncertainty_count(report, status) do
    report
    |> rows()
    |> Enum.count(
      &(OperationalFeedback.maneuver_review_execution_uncertainty_status(&1) == status)
    )
  end

  # Counts from the rows, or else the report's own count map when it has none.
  def maneuver_id_counts(report) do
    case rows(report) do
      [] ->
        Map.get(report, "maneuver_id_counts")

      rows ->
        rows
        |> Enum.map(&OperationalFeedback.maneuver_review_feedback_key/1)
        |> count_source_report_values()
    end
  end

  def required_operator_action_counts(report) do
    case rows(report) do
      [] ->
        Map.get(report, "required_operator_action_counts")

      rows ->
        rows
        |> Enum.map(&Map.get(&1, "required_operator_action"))
        |> count_source_report_values()
    end
  end

  def input_keys(reports, feedback_fun) do
    reports
    |> Enum.flat_map(&(&1 |> feedback_fun.() |> OperationalFeedback.data_keys()))
    |> Enum.uniq()
    |> Enum.sort()
  end

  ## Directions

  # Counts of the activities (or else windows) per direction its rows route, or else
  # the report's own direction counts.
  def direction_counts(report) do
    case direction_pairs(report, &(activity_id(&1) || window_id(&1))) do
      [] -> declared_direction_counts(Map.get(report, "direction_counts"))
      pairs -> pairs |> ids_by_direction() |> id_counts()
    end
  end

  def activity_ids_by_direction(report) do
    case direction_pairs(report, &activity_id/1) do
      [] -> value_lists(Map.get(report, "activity_ids_by_direction"))
      pairs -> ids_by_direction(pairs)
    end
  end

  def window_ids_by_direction(report) do
    case direction_pairs(report, &window_id/1) do
      [] -> value_lists(Map.get(report, "window_ids_by_direction"))
      pairs -> ids_by_direction(pairs)
    end
  end

  defp direction_pairs(report, identifier_fun) do
    report
    |> rows()
    |> Enum.map(&{row_direction(&1), identifier_fun.(&1)})
    |> Enum.reject(fn {direction, identifier} ->
      direction in [nil, ""] or identifier in [nil, ""]
    end)
  end

  defp row_direction(row) do
    [
      row["direction"],
      Map.get(@window_type_directions, row["window_type"]),
      row["activity_type"],
      row["type"],
      get_in(row, ["activity_context", "direction"]),
      get_in(row, ["source_activity", "direction"]),
      get_in(row, ["source_activity", "activity_context", "direction"])
    ]
    |> Enum.map(&normalize_direction/1)
    |> Enum.find(&(&1 not in [nil, "", "contact"]))
  end

  defp normalize_direction(direction) when direction in [nil, ""], do: nil

  defp normalize_direction(direction) do
    direction
    |> EncodedValue.value()
    |> String.trim()
    |> String.downcase()
    |> String.replace(~r/[\s-]+/, "_")
    |> case do
      token when is_map_key(@direction_aliases, token) -> Map.fetch!(@direction_aliases, token)
      token when token in ["nil", ""] -> nil
      token -> token
    end
  end

  defp activity_id(row) do
    first_stable_id([
      row["activity_id"],
      row["source_activity_id"],
      get_in(row, ["activity_context", "activity_id"]),
      get_in(row, ["activity_context", "id"]),
      get_in(row, ["source_activity", "id"]),
      get_in(row, ["source_activity", "activity_id"])
    ])
  end

  defp window_id(row) do
    first_stable_id([
      row["command_window_id"],
      row["id"],
      get_in(row, ["activity_context", "command_window_id"]),
      get_in(row, ["source_activity_context", "command_window_id"]),
      get_in(row, ["source_activity", "command_window_id"]),
      get_in(row, ["source_activity", "activity_context", "command_window_id"])
    ])
  end

  defp first_stable_id(values) do
    values
    |> Enum.map(&ValueEncoding.stable_id_or_nil/1)
    |> Enum.find(&(&1 not in [nil, ""]))
  end

  defp ids_by_direction(pairs) do
    pairs
    |> Enum.group_by(fn {key, _value} -> to_string(key) end, fn {_key, value} -> value end)
    |> Map.new(fn {key, values} -> {key, sorted_ids(values)} end)
    |> non_empty_map()
  end

  defp id_counts(nil), do: nil
  defp id_counts(ids_by_key), do: Map.new(ids_by_key, fn {key, ids} -> {key, length(ids)} end)

  defp sorted_ids(values) do
    values
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.map(&to_string/1)
    |> Enum.uniq()
    |> Enum.sort()
    |> case do
      [] -> nil
      values -> values
    end
  end

  defp declared_direction_counts(%{} = counts) do
    counts
    |> Enum.reduce(%{}, fn {direction, count}, acc ->
      case {normalize_direction(direction), NumericValue.value(count)} do
        {nil, _count} -> acc
        {_direction, nil} -> acc
        {direction, count} -> Map.update(acc, direction, trunc(count), &(&1 + trunc(count)))
      end
    end)
    |> non_empty_map()
  end

  defp declared_direction_counts(_counts), do: nil

  defp value_lists(%{} = value_map) do
    value_map
    |> Enum.reduce(%{}, fn {key, values}, acc ->
      case sorted_string_values(List.wrap(values)) do
        [] -> acc
        values -> Map.put(acc, to_string(key), values)
      end
    end)
    |> non_empty_map()
  end

  defp value_lists(_value), do: nil

  defp rows(report), do: report |> Map.get("rows", []) |> Enum.map(&EncodedValue.stringify_keys/1)

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map
end
