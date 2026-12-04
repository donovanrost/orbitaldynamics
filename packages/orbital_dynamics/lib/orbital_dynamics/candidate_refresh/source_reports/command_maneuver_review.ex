defmodule OrbitalDynamics.CandidateRefresh.SourceReports.CommandManeuverReview do
  @moduledoc false

  # Collects the command window and maneuver review families. Each family
  # module provides `entries/2`, `review_entries/3` and `report?/1`.

  alias OrbitalDynamics.CandidateRefresh.SourceReports.CommandWindow
  alias OrbitalDynamics.CandidateRefresh.SourceReports.ManeuverReview
  alias OrbitalDynamics.CandidateRefresh.SourceReports.TimelineCollection

  def command_window_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun
      ) do
    reports(
      refresh,
      source_result_artifacts_fun,
      inherit_result_artifact_trust_boundary_fun,
      CommandWindow,
      ["source_command_window_report", "command_window_report"]
    )
  end

  def maneuver_review_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun
      ) do
    reports(
      refresh,
      source_result_artifacts_fun,
      inherit_result_artifact_trust_boundary_fun,
      ManeuverReview,
      ["source_maneuver_review_report", "maneuver_review_report"]
    )
  end

  defp reports(refresh, source_result_artifacts_fun, inherit_fun, family, report_keys) do
    refresh
    |> TimelineCollection.direct_entries(report_keys, &family.entries/2)
    |> Kernel.++(
      refresh
      |> source_result_artifacts_fun.()
      |> Enum.flat_map(fn {path, artifact} ->
        TimelineCollection.inherited_entries(
          path,
          TimelineCollection.stringify_keys(artifact),
          report_keys,
          &family.entries/2,
          inherit_fun
        )
      end)
    )
    |> Kernel.++(
      TimelineCollection.review_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_fun,
        &TimelineCollection.stringify_keys/1,
        &family.review_entries/3
      )
    )
    |> TimelineCollection.accepted_reports(
      &family.report?/1,
      &TimelineCollection.stringify_keys/1
    )
  end
end
