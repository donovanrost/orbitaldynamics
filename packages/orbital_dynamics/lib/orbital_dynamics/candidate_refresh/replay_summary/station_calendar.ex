defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.StationCalendar do
  @moduledoc false

  alias __MODULE__.Summary
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  def replay(refresh_or_artifact) do
    {station_summary, summary_source, replay_scope} = selected_summary(refresh_or_artifact, nil)

    summary(station_summary, summary_source, replay_scope)
  end

  def summary(station_summary, summary_source, replay_scope),
    do: Summary.summary(station_summary, summary_source, replay_scope)

  @doc """
  The station calendar summary to replay: the candidate source's branch summary when
  present, else the family summary of `source_reports` (built from the refresh when
  `nil`). Returns `{summary, summary_source, replay_scope}`.
  """
  def selected_summary(refresh_or_artifact, source_reports) do
    branch_station_summary =
      SourceReportSummary.branch_family(
        refresh_or_artifact,
        "station_calendar_report",
        &OrbitalDynamics.CampaignEvidence.Families.Summary.input_provenance/1
      )

    station_summary =
      branch_station_summary || source_report_station_summary(refresh_or_artifact, source_reports)

    if branch_station_summary do
      {station_summary,
       "candidate_refresh.candidate_source.candidate_refresh_request_source_report_summary.station_calendar_report",
       "station_calendar_candidate_source_report_summary_only"}
    else
      {station_summary, "candidate_refresh.source_report_provenance.station_calendar_report",
       "station_calendar_source_report_provenance_only"}
    end
  end

  defp source_report_station_summary(refresh_or_artifact, nil) do
    refresh_or_artifact
    |> source_report_summary()
    |> Map.get("station_calendar_report")
    |> Kernel.||(%{})
  end

  defp source_report_station_summary(_refresh_or_artifact, source_reports),
    do: Map.get(source_reports, "station_calendar_report", %{})

  defp source_report_summary(refresh_or_artifact) when is_map(refresh_or_artifact) do
    refresh_or_artifact
    |> ValueEncoding.stringify_keys()
    |> SourceReportSummary.source_reports(
      &OrbitalDynamics.CampaignEvidence.Families.Summary.input_provenance/1
    )
  end

  defp source_report_summary(_refresh_or_artifact), do: source_report_summary(%{})
end
