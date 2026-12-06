defmodule OrbitalDynamics.ReviewServices do
  @moduledoc """
  The review services campaign evidence calls (`OrbitalDynamics.CampaignEvidence.ReviewServices`),
  implemented with the operational readiness and timeline feedback report builders.

  Registered under `:campaign_evidence_review_services` in `mix.exs`. This moves to
  `orbital_review` when that package is carved (G3).
  """

  @behaviour OrbitalDynamics.CampaignEvidence.ReviewServices

  alias OrbitalDynamics.OperationalReadiness
  alias OrbitalDynamics.TimelineFeedbackReport

  @impl true
  def operational_readiness_report(artifact), do: OperationalReadiness.report(artifact)

  @impl true
  def timeline_feedback_report(planned_activities, realized_activities, opts),
    do: TimelineFeedbackReport.reconcile(planned_activities, realized_activities, opts)
end
