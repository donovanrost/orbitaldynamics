defmodule Orbital.Review.ReviewServices do
  @moduledoc """
  The review services campaign evidence calls (`Orbital.CampaignEvidence.Common.ReviewServices`),
  implemented with the operational readiness and timeline feedback report builders.

  Registered under `:campaign_evidence_review_services` in orbital_review's `mix.exs`.
  """

  @behaviour Orbital.CampaignEvidence.Common.ReviewServices

  alias Orbital.Review.OperationalReadiness
  alias Orbital.Review.TimelineFeedbackReport

  @impl true
  def operational_readiness_report(artifact), do: OperationalReadiness.report(artifact)

  @impl true
  def timeline_feedback_report(planned_activities, realized_activities, opts),
    do: TimelineFeedbackReport.reconcile(planned_activities, realized_activities, opts)
end
