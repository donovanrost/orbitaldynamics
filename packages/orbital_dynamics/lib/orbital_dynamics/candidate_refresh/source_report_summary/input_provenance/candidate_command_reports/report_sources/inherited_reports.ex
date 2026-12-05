defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.InputProvenance.CandidateCommandReports.ReportSources.InheritedReports do
  @moduledoc false

  def reports(refresh, reports_fun) do
    reports_fun.(refresh)
  end
end
