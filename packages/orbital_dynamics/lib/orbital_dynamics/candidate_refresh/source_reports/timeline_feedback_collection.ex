defmodule OrbitalDynamics.CandidateRefresh.SourceReports.TimelineFeedbackCollection do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.SourceReports.EntryFallbacks
  alias OrbitalDynamics.CandidateRefresh.SourceReports.TimelineCollection

  @report_keys ["source_timeline_feedback_report", "timeline_feedback_report"]

  # Feedback reports are single maps: lists are not expanded, mission-state
  # copies of root reports are dropped, and result artifacts only contribute
  # nested maps (which inherit the artifact's trust boundary).
  def reports(refresh, source_result_artifacts_fun) do
    refresh
    |> TimelineCollection.direct_sources(@report_keys)
    |> TimelineCollection.reject_root_shadowed_mission_state_reports()
    |> Kernel.++(result_artifact_reports(refresh, source_result_artifacts_fun))
    |> TimelineCollection.flat_map_entries(&entries/2)
    |> Enum.map(fn {path, report} ->
      {path, TimelineCollection.stringify_keys_preserving_lists(report)}
    end)
  end

  defp result_artifact_reports(refresh, source_result_artifacts_fun) do
    refresh
    |> source_result_artifacts_fun.()
    |> Enum.flat_map(fn {path, artifact} ->
      EntryFallbacks.map_entry(path, artifact, &result_artifact_entries/2)
    end)
  end

  defp result_artifact_entries(path, %{} = artifact) do
    artifact = TimelineCollection.stringify_keys_preserving_lists(artifact)

    exact = if report?(artifact), do: [{path, artifact}], else: []

    nested =
      Enum.flat_map(@report_keys, fn report_key ->
        case Map.get(artifact, report_key) do
          %{} = report ->
            [
              {"#{path}.#{report_key}",
               TimelineCollection.inherit_trust_boundary(report, artifact)}
            ]

          _report ->
            []
        end
      end)

    exact ++ nested
  end

  defp entries(path, value) do
    EntryFallbacks.map_entry(path, value, fn entry_path, entry_value ->
      report = TimelineCollection.stringify_keys_preserving_lists(entry_value)

      if report?(report) do
        {entry_path, report}
      end
    end)
  end

  defp report?(%{} = report), do: is_list(Map.get(report, "rows") || Map.get(report, :rows))
  defp report?(_report), do: false
end
