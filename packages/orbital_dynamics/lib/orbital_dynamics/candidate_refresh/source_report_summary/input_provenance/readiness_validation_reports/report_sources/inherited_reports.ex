defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.InputProvenance.ReadinessValidationReports.ReportSources.InheritedReports do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.SourceReports.Collection,
    as: SourceReportCollection

  alias OrbitalDynamics.CandidateRefresh.ResultArtifactTrustBoundary

  def reports(refresh, reports_fun) do
    reports_fun.(
      refresh,
      &SourceReportCollection.result_artifacts/1,
      &ResultArtifactTrustBoundary.inherit/2
    )
  end

  def quality_gate_reports(refresh, reports_fun) do
    reports_fun.(
      refresh,
      &SourceReportCollection.result_artifacts/1,
      &ResultArtifactTrustBoundary.inherit_quality_gate/2
    )
  end
end
