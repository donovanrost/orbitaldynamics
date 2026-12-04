defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.InputProvenance.CandidateCommandReports.ReportSources.InheritedReports do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ResultArtifactTrustBoundary

  def reports(refresh, reports_fun) do
    reports_fun.(
      refresh,
      &ResultArtifactTrustBoundary.inherit/2
    )
  end
end
