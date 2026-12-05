defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.InputProvenance.ReadinessValidationReports.ReportSources.InheritedReports do
  @moduledoc false

  def reports(refresh, reports_fun) do
    reports_fun.(refresh)
  end

  def quality_gate_reports(refresh, reports_fun) do
    reports_fun.(refresh)
  end
end
