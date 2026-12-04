defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.TimelineDiffIntegrity.TimelineDiffReport do
  @moduledoc false
  # Values read from one `timeline_diff_report.v1`: its rows' statuses, the source
  # and replacement activity ids they name, duplicate timeline identities and the
  # operational feedback changes they carry. Explicit report fields are used when
  # the report has no rows.

  alias OrbitalDynamics.CandidateRefresh.OperationalFeedback
  alias OrbitalDynamics.CandidateRefresh.SourceObjectives.TimelineDiff, as: SourceObjectives
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [count_source_report_values: 1, numeric_report_count: 2, source_rows: 1]

  # Activity ids by side: the report's fallback count map and the row fields (or
  # nested paths) that name the activity.
  @activity_ids %{
    source:
      {"source_activity_id_counts",
       [
         "source_activity_id",
         "activity_id",
         "removed_activity_id",
         "changed_activity_id",
         ["source_timeline_identity", "activity_id"],
         ["timeline_identity", "activity_id"],
         ["source_activity_context", "activity_id"],
         ["source_activity_context", "id"],
         ["source_activity", "activity_id"],
         ["source_activity", "id"]
       ]},
    replacement:
      {"replacement_activity_id_counts",
       [
         "replacement_activity_id",
         "selected_activity_id",
         "candidate_activity_id",
         ["replacement_timeline_identity", "activity_id"],
         ["replacement_activity_context", "activity_id"],
         ["replacement_activity_context", "id"],
         ["replacement_activity", "activity_id"],
         ["replacement_activity", "id"]
       ]}
  }

  @duplicate_identity_scopes ["source", "replacement", "source_and_replacement"]

  def contract(report) do
    Map.get(report, "source_summary_schema_contract") || Map.get(report, "schema_contract")
  end

  def row_count(report), do: report |> source_rows() |> length()

  # Rows whose feedback reflects `change`.
  def change_count(report, change), do: report |> source_rows() |> Enum.count(change_row(change))

  def status_counts(report, row_field), do: report |> source_rows() |> value_counts(row_field)

  def source_status_counts(report, report_field, row_field) do
    case source_rows(report) do
      [] -> Map.get(report, report_field)
      rows -> value_counts(rows, row_field)
    end
  end

  def activity_id_counts(report, side) do
    {report_field, paths} = Map.fetch!(@activity_ids, side)

    case source_rows(report) do
      [] ->
        Map.get(report, report_field)

      rows ->
        rows
        |> Enum.flat_map(&activity_ids(&1, paths))
        |> count_source_report_values()
    end
  end

  def duplicate_identity_scope_counts(report) do
    report |> source_rows() |> value_counts("duplicate_timeline_identity_scope")
  end

  def duplicate_identity_count(report) do
    explicit_or_row_count(report, "duplicate_timeline_identity_count", &duplicate_identity?/1)
  end

  # Rows that duplicate the "source" or "replacement" identity; a row duplicating
  # both counts for each.
  def duplicate_identity_count(report, scope) do
    explicit_or_row_count(
      report,
      "duplicate_#{scope}_timeline_identity_count",
      &duplicate_identity_scope?(&1, scope)
    )
  end

  defp explicit_or_row_count(report, field, row_predicate) do
    case numeric_report_count(report, field) do
      0 -> report |> source_rows() |> Enum.count(row_predicate)
      count -> count
    end
  end

  defp duplicate_identity?(row) do
    row["timeline_identity_collision"] == true or
      row["duplicate_timeline_identity_scope"] in @duplicate_identity_scopes
  end

  defp duplicate_identity_scope?(row, scope) do
    case row["duplicate_timeline_identity_scope"] do
      ^scope -> true
      "source_and_replacement" -> scope in ["source", "replacement"]
      _scope -> false
    end
  end

  defp activity_ids(row, paths) do
    paths
    |> Enum.flat_map(fn
      path when is_list(path) -> List.wrap(get_in(row, path))
      path -> List.wrap(Map.get(row, path))
    end)
    |> List.flatten()
    |> Enum.map(&ValueEncoding.stable_id_or_nil/1)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
  end

  # Raw row values, counted without normalizing them.
  defp value_counts(rows, field) do
    rows
    |> Enum.map(&Map.get(&1, field))
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.frequencies()
    |> case do
      counts when counts == %{} -> nil
      counts -> counts
    end
  end

  defp change_row(:removed_downlink),
    do: &OperationalFeedback.timeline_diff_removed_downlink_feedback_row?/1

  defp change_row(:removed_observation),
    do: &SourceObjectives.removed_observation_objective_row?/1

  defp change_row(:changed_downlink_shortfall),
    do: &OperationalFeedback.timeline_diff_changed_downlink_shortfall_feedback_row?/1

  defp change_row(:changed_contact_feedback),
    do: &OperationalFeedback.timeline_diff_changed_contact_feedback_row?/1

  defp change_row(:changed_observation),
    do: &SourceObjectives.changed_observation_objective_row?/1

  defp change_row(:changed_observation_quality_feedback),
    do: &OperationalFeedback.timeline_diff_changed_observation_quality_feedback_row?/1

  defp change_row(:changed_command_feedback),
    do: &OperationalFeedback.timeline_diff_changed_command_feedback_row?/1

  defp change_row(:changed_maneuver_feedback),
    do: &OperationalFeedback.timeline_diff_changed_maneuver_feedback_row?/1
end
