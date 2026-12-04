defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.InputProvenance.ReadinessValidationReports.ReportSources.InheritedReports do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ResultArtifactTrustBoundary

  def reports(refresh, reports_fun) do
    reports_fun.(
      refresh,
      &ResultArtifactTrustBoundary.inherit/2
    )
  end

  def quality_gate_reports(refresh, reports_fun) do
    reports_fun.(
      refresh,
      &ResultArtifactTrustBoundary.inherit_quality_gate/2
    )
  end
end
