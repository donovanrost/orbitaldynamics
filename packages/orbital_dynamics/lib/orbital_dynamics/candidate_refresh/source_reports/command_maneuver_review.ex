defmodule OrbitalDynamics.CandidateRefresh.SourceReports.CommandManeuverReview do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.SourceReports.CommandWindow
  alias OrbitalDynamics.CandidateRefresh.SourceReports.ManeuverReview

  defdelegate command_window_reports(refresh, source_result_artifacts_fun, inherit_fun),
    to: CommandWindow,
    as: :reports

  defdelegate maneuver_review_reports(refresh, source_result_artifacts_fun, inherit_fun),
    to: ManeuverReview,
    as: :reports
end
