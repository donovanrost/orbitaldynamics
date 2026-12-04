defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.TimelineFeedback do
  @moduledoc false
  # Summarizes the `timeline_feedback_report.v1` inputs of a candidate refresh, and
  # describes where one report's operational feedback came from.

  alias OrbitalDynamics.CandidateRefresh.OperationalFeedback
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.EncodedValue
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding
  alias OrbitalDynamics.TimelineFeedback, as: TimelineFeedbackReport

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [
      compact_map: 1,
      count_source_report_values: 1,
      merge_count_maps: 1,
      report_station_reservation_evidence_count: 1,
      report_station_reservation_expiration_evidence_count: 1,
      sum_report_count: 2
    ]

  @activity_id_paths [
    ["activity_id"],
    ["planned_activity_id"],
    ["realized_activity_id"],
    ["source_activity_id"],
    ["source_activity_context", "activity_id"],
    ["source_activity_context", "id"],
    ["realized_activity_context", "activity_id"],
    ["realized_activity_context", "planned_activity_id"],
    ["realized_activity_context", "realized_activity_id"]
  ]

  # Per-report source counts: {source field, recorded report field, row field}.
  @source_counts [
    {"source_report_status_counts", "status_counts", "status"},
    {"source_feedback_kind_counts", "feedback_kind_counts", "feedback_kind"},
    {"source_match_strategy_counts", "match_strategy_counts", "match_strategy"},
    {"source_cadence_import_status_counts", "cadence_import_status_counts",
     "cadence_import_status"}
  ]

  def report_input_summary([]), do: nil

  # Fields are computed in the order the summary has always used, so malformed
  # input raises the same error as before.
  def report_input_summary(sources) do
    reports = Enum.map(sources, fn {_path, report} -> report end)
    trust_boundaries = OperationalFeedback.source_timeline_feedback_trust_boundaries(reports)

    %{
      "paths" => Enum.map(sources, fn {path, _report} -> path end),
      "contract" => "timeline_feedback_report.v1",
      "count" => length(sources),
      "station_reservation_evidence_row_count" =>
        sum_report_count(reports, &report_station_reservation_evidence_count/1),
      "station_reservation_expiration_evidence_row_count" =>
        sum_report_count(reports, &report_station_reservation_expiration_evidence_count/1),
      "trust_boundary_status" => trust_boundary_status(trust_boundaries),
      "trust_boundaries" => trust_boundaries,
      "row_count" => sum_report_count(reports, &row_count/1),
      "input_keys" =>
        reports
        |> Enum.flat_map(
          &(&1
            |> TimelineFeedbackReport.operational_feedback()
            |> OperationalFeedback.data_keys())
        )
        |> Enum.uniq()
        |> Enum.sort(),
      "status_counts" => merge_field_counts(reports, "status"),
      "feedback_kind_counts" => merge_field_counts(reports, "feedback_kind"),
      "match_strategy_counts" => merge_field_counts(reports, "match_strategy"),
      "activity_id_counts" => reports |> Enum.map(&activity_id_counts/1) |> merge_count_maps(),
      "cadence_import_status_counts" => merge_field_counts(reports, "cadence_import_status")
    }
    |> compact_map()
  end

  # The operational feedback source a report records, or one built from its rows.
  def timeline_feedback_report_source(
        %{"operational_feedback_provenance" => %{"sources" => sources}} = report
      )
      when is_list(sources) do
    trust_boundaries = OperationalFeedback.source_timeline_feedback_trust_boundaries(report)

    sources
    |> Enum.find(&(&1["source"] == "timeline_feedback_report.rows"))
    |> case do
      %{} = source -> source
      _source -> %{}
    end
    |> Map.put("trust_boundary_status", trust_boundary_status(trust_boundaries))
    |> put_present("trust_boundaries", trust_boundaries)
  end

  def timeline_feedback_report_source(%{} = report) do
    feedback = TimelineFeedbackReport.operational_feedback(report)
    trust_boundaries = OperationalFeedback.source_timeline_feedback_trust_boundaries(report)

    source = %{
      "source" => "timeline_feedback_report.rows",
      "source_report_contract" =>
        Map.get(report, "schema_contract", "timeline_feedback_report.v1"),
      "source_report_count" => 1,
      "source_report_row_count" => row_count(report),
      "input_keys" => OperationalFeedback.data_keys(feedback),
      "trust_boundary_status" => trust_boundary_status(trust_boundaries),
      "trust_boundaries" => trust_boundaries,
      "source_station_reservation_evidence_row_count" =>
        report_station_reservation_evidence_count(report),
      "source_station_reservation_expiration_evidence_row_count" =>
        report_station_reservation_expiration_evidence_count(report)
    }

    source_counts =
      Map.new(@source_counts, fn {field, recorded_field, row_field} ->
        counts =
          case Map.get(report, "rows", []) do
            [] -> Map.get(report, recorded_field)
            _rows -> field_counts(report, row_field)
          end

        {field, counts}
      end)

    source
    |> Map.merge(source_counts)
    |> compact_map()
  end

  defp put_present(map, _key, nil), do: map
  defp put_present(map, key, value), do: Map.put(map, key, value)

  defp trust_boundary_status([]), do: "missing"
  defp trust_boundary_status(_trust_boundaries), do: "declared"

  defp row_count(report), do: length(Map.get(report, "rows", []))

  defp rows(report) do
    report
    |> Map.get("rows", [])
    |> Enum.map(&EncodedValue.stringify_keys_preserving_values/1)
  end

  defp merge_field_counts(reports, field),
    do: reports |> Enum.map(&field_counts(&1, field)) |> merge_count_maps()

  defp field_counts(report, field),
    do: report |> rows() |> Enum.map(&Map.get(&1, field)) |> count_source_report_values()

  # Activity ids counted from the rows, or the counts a report without rows records.
  defp activity_id_counts(report) do
    case Map.get(report, "rows", []) do
      [] ->
        Map.get(report, "activity_id_counts")

      _rows ->
        report
        |> rows()
        |> Enum.map(fn row ->
          @activity_id_paths
          |> Enum.map(&get_in(row, &1))
          |> Enum.map(&ValueEncoding.stable_id_or_nil/1)
          |> Enum.find(&(&1 not in [nil, ""]))
        end)
        |> count_source_report_values()
    end
  end
end
