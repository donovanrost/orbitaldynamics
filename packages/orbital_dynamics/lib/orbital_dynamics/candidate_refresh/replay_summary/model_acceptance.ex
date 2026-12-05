defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.ModelAcceptance do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary

  alias __MODULE__.Summary

  @family "model_acceptance_report"

  def replay(refresh_or_artifact) do
    {model_acceptance_summary, summary_source, replay_scope} =
      source_summary(refresh_or_artifact, fn ->
        refresh_or_artifact
        |> SourceReportSummary.build()
        |> get_in(["source_reports", @family]) || %{}
      end)

    summary(model_acceptance_summary, summary_source, replay_scope)
  end

  # The candidate-source branch family when present, else `fallback.()`, with the
  # summary source and replay scope that name it.
  @doc false
  def source_summary(refresh_or_artifact, fallback) do
    branch_model_acceptance_summary =
      SourceReportSummary.branch_family(
        refresh_or_artifact,
        @family,
        &OrbitalDynamics.CampaignEvidence.Families.Summary.input_provenance/1
      )

    if branch_model_acceptance_summary do
      {
        branch_model_acceptance_summary,
        "candidate_refresh.candidate_source.candidate_refresh_request_source_report_summary.model_acceptance_report",
        "model_acceptance_candidate_source_report_summary_only"
      }
    else
      {
        fallback.(),
        "candidate_refresh.source_report_provenance.model_acceptance_report",
        "model_acceptance_source_report_provenance_only"
      }
    end
  end

  def summary(model_acceptance_summary, summary_source, replay_scope) do
    Summary.summary(model_acceptance_summary, summary_source, replay_scope)
  end
end
