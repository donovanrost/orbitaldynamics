defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.ContactContentionResolution do
  @moduledoc false

  alias __MODULE__.Summary
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.InputProvenance

  @family "contact_contention_resolution_report"

  def replay(refresh_or_artifact) do
    {resolution_summary, summary_source, replay_scope} =
      replay_input(refresh_or_artifact, fn ->
        refresh_or_artifact
        |> SourceReportSummary.build()
        |> get_in(["source_reports", @family]) || %{}
      end)

    summary(resolution_summary, summary_source, replay_scope)
  end

  def summary(resolution_summary, summary_source, replay_scope) do
    Summary.summary(resolution_summary, summary_source, replay_scope)
  end

  @doc """
  The family summary to replay, with its source and replay scope: the candidate
  source's own summary when the refresh request carries one, otherwise `source_summary.()`.
  """
  def replay_input(refresh_or_artifact, source_summary) do
    if branch_summary =
         SourceReportSummary.branch_family(
           refresh_or_artifact,
           @family,
           &InputProvenance.build/1
         ) do
      {branch_summary,
       "candidate_refresh.candidate_source.candidate_refresh_request_source_report_summary.contact_contention_resolution_report",
       "contact_contention_resolution_candidate_source_report_summary_only"}
    else
      {source_summary.(),
       "candidate_refresh.source_report_provenance.contact_contention_resolution_report",
       "contact_contention_resolution_source_report_provenance_only"}
    end
  end
end
