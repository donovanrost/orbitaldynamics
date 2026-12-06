defmodule Orbital.CampaignEvidence.Families.OperationalTimeline.Summary.Report do
  @moduledoc false
  # Values read from one `operational_timeline_report.v2` input: its activity rows,
  # the operational feedback they carry and their timeline integrity issues.

  alias Orbital.CampaignEvidence.CandidateRefresh.OperationalFeedback
  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.EncodedValue
  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.StableIds

  import Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common,
    only: [count_source_report_values: 1, numeric_report_count: 2]

  # Rows counted as operational feedback: {feedback, row predicate}.
  @feedback [
    {"contact", &OperationalFeedback.operational_timeline_contact_feedback_row?/1},
    {"command", &OperationalFeedback.operational_timeline_command_feedback_row?/1},
    {"maneuver", &OperationalFeedback.operational_timeline_maneuver_feedback_row?/1},
    {"observation", &OperationalFeedback.operational_timeline_observation_feedback_row?/1},
    {"station_throughput",
     &OperationalFeedback.operational_timeline_station_throughput_feedback_row?/1}
  ]

  @dependency_issue_fields ~w(
    missing_dependency_activity_ids
    missing_dependency_timeline_ids
    dependency_cycle_activity_ids
    dependency_cycle_timeline_ids
    dependency_order_violation_activity_ids
    dependency_order_violation_timeline_ids
  )

  @exclusivity_issue_fields ~w(
    exclusivity_violation_activity_ids
    exclusivity_violation_timeline_ids
    exclusivity_violation_group
  )

  # Integrity issues: issue => {row issue count field, row issue fields}. A row's
  # issue fields may also sit in one of its activity contexts.
  @integrity_issues %{
    timeline:
      {"timeline_integrity_issue_count", @dependency_issue_fields ++ @exclusivity_issue_fields},
    dependency: {"dependency_issue_count", @dependency_issue_fields},
    exclusivity: {"exclusivity_issue_count", @exclusivity_issue_fields}
  }

  @context_fields ["activity_context", "source_activity_context", "import_activity_context"]

  def feedback, do: @feedback

  @doc "Integrity issue count fields: `{field, issue}`."
  def integrity_issue_counts,
    do: [
      {"timeline_integrity_issue_count", :timeline},
      {"dependency_integrity_issue_count", :dependency},
      {"exclusivity_integrity_issue_count", :exclusivity}
    ]

  def rows(report) do
    report
    |> Map.get("rows", [])
    |> Enum.map(&EncodedValue.stringify_keys_preserving_values/1)
  end

  def row_count(report), do: length(Map.get(report, "rows", []))

  def feedback_count(report, row_predicate), do: report |> rows() |> Enum.count(row_predicate)

  def value_counts(report, field) do
    report
    |> rows()
    |> Enum.map(&Map.get(&1, field))
    |> count_source_report_values()
  end

  def activity_id_counts(report) do
    case rows(report) do
      [] -> Map.get(report, "activity_id_counts")
      rows -> rows |> Enum.map(&row_activity_id/1) |> count_source_report_values()
    end
  end

  def required_operator_action_counts(report) do
    case Map.get(report, "rows", []) do
      [] -> Map.get(report, "required_operator_action_counts")
      _rows -> value_counts(report, "required_operator_action")
    end
  end

  # The rows' declared issue counts, or else the rows with any of the issue's fields.
  def issue_count(report, issue) do
    rows = rows(report)
    {row_count_field, issue_fields} = Map.fetch!(@integrity_issues, issue)

    row_total =
      rows
      |> Enum.map(&numeric_report_count(&1, row_count_field))
      |> Enum.sum()

    if row_total > 0,
      do: row_total,
      else: Enum.count(rows, &issue_row?(&1, issue_fields))
  end

  def issue_type_counts(report) do
    report
    |> rows()
    |> Enum.flat_map(&(Map.get(&1, "timeline_integrity_issue_types") |> List.wrap()))
    |> count_source_report_values()
  end

  def input_keys(report) do
    report
    |> OperationalFeedback.operational_timeline_report_feedback()
    |> OperationalFeedback.data_keys()
  end

  defp row_activity_id(row) do
    [
      row["activity_id"],
      row["id"],
      row["source_activity_id"],
      get_in(row, ["source_activity_context", "activity_id"]),
      get_in(row, ["source_activity_context", "id"]),
      get_in(row, ["timeline_identity", "activity_id"]),
      get_in(row, ["timeline_identity", "id"])
    ]
    |> Enum.map(&StableIds.stable_id_or_nil/1)
    |> Enum.find(&(&1 not in [nil, ""]))
  end

  defp issue_row?(%{} = row, issue_fields) do
    Enum.any?(issue_fields, fn field ->
      value = row[field] || Enum.find_value(@context_fields, &get_in(row, [&1, field]))
      present?(value)
    end)
  end

  defp present?(values) when is_list(values), do: Enum.any?(values, &present?/1)
  defp present?(%{} = value), do: map_size(value) > 0
  defp present?(value), do: value not in [nil, "", false]
end
