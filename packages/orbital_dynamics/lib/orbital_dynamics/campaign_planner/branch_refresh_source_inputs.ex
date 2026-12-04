defmodule OrbitalDynamics.CampaignPlanner.BranchRefreshSourceInputs do
  @moduledoc false

  # The mission state source reports a branch candidate refresh is given
  # beyond the families' own inputs: merged timeline feedback and
  # operational timeline reports, and result artifact reports for source
  # inputs no family found.

  alias OrbitalDynamics.CampaignPlanner.{ReviewSourceReports, StrategyCandidateSource}
  alias OrbitalDynamics.CampaignPlanner.SourceReports.Collection

  def timeline_feedback_source_report(mission_state),
    do: merged_report(mission_state, "source_timeline_feedback_report")

  def timeline_feedback_report_input(mission_state),
    do: merged_report(mission_state, "timeline_feedback_report")

  def operational_timeline_source_report(mission_state),
    do: merged_report(mission_state, "source_operational_timeline_report")

  def operational_timeline_report_input(mission_state),
    do: merged_report(mission_state, "operational_timeline_report")

  @doc "The first report with every report's rows and their summed row count."
  def merge_reports(reports_with_sources) do
    reports = Enum.map(reports_with_sources, fn {report, _source_path} -> report end)

    reports
    |> List.first(%{})
    |> Map.put("rows", Enum.flat_map(reports, &(Map.get(&1, "rows", []) || [])))
    |> Map.put(
      "row_count",
      Enum.sum(Enum.map(reports, &ReviewSourceReports.timeline_feedback_report_row_count/1))
    )
  end

  @doc """
  The source report inputs with each missing candidate refresh source input
  (but timeline feedback and operational timeline reports) taken from the
  reports the mission state's result artifacts embed under its source and
  canonical keys.
  """
  def put_missing_candidate_refresh_result_artifact_source_aliases(source_reports, mission_state) do
    StrategyCandidateSource.source_report_input_fields()
    |> Enum.reject(fn {source_key, _canonical_key} ->
      source_key in ["source_timeline_feedback_report", "source_operational_timeline_report"]
    end)
    |> Enum.reduce(source_reports, fn {source_key, canonical_key}, acc ->
      if StrategyCandidateSource.source_report_input_present?(Map.get(acc, source_key)) do
        acc
      else
        [source_key, canonical_key]
        |> Enum.flat_map(&Collection.embedded(mission_state, "mission_state", [&1]))
        |> Collection.report_or_reports()
        |> case do
          nil -> acc
          value -> Map.put(acc, source_key, value)
        end
      end
    end)
  end

  def non_empty_report(%{} = report) when map_size(report) > 0, do: report
  def non_empty_report(_report), do: nil

  defp merged_report(mission_state, key) do
    mission_state
    |> Collection.stringified()
    |> Collection.direct("mission_state", [key])
    |> case do
      [{report, _source_path}] -> report
      [_ | _] = reports -> merge_reports(reports)
      [] -> %{}
    end
    |> non_empty_report()
  end
end
