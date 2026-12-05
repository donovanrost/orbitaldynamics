defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.ContactContention do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary

  alias __MODULE__.Summary

  @family "contact_contention_report"

  def replay(refresh_or_artifact) do
    branch_summary(refresh_or_artifact, fn ->
      refresh_or_artifact
      |> SourceReportSummary.build()
      |> get_in(["source_reports", @family]) || %{}
    end)
  end

  # Summarizes the candidate-source branch family when present, else `fallback.()`.
  @doc false
  def branch_summary(refresh_or_artifact, fallback) do
    branch_contention_summary =
      SourceReportSummary.branch_family(
        refresh_or_artifact,
        @family,
        &OrbitalDynamics.CampaignEvidence.Families.Summary.input_provenance/1
      )

    if branch_contention_summary do
      summary(
        branch_contention_summary,
        "candidate_refresh.candidate_source.candidate_refresh_request_source_report_summary.contact_contention_report",
        "contact_contention_candidate_source_report_summary_only"
      )
    else
      summary(
        fallback.(),
        "candidate_refresh.source_report_provenance.contact_contention_report",
        "contact_contention_source_report_provenance_only"
      )
    end
  end

  def summary(contention_summary, summary_source, replay_scope) do
    Summary.summary(contention_summary, summary_source, replay_scope)
  end
end
