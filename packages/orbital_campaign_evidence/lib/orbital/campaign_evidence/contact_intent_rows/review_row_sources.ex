defmodule Orbital.CampaignEvidence.ContactIntentRows.ReviewRowSources do
  @moduledoc false

  alias Orbital.CampaignEvidence.CandidateDiffPressureEvents
  alias Orbital.CampaignEvidence.CommandWindowOperationalFeedback
  alias Orbital.CampaignEvidence.ConstraintReviewRows
  alias Orbital.CampaignEvidence.ContactAllocationReviewRows
  alias Orbital.CampaignEvidence.ContactIntentRows.ReviewRows, as: ContactIntentReviewRows
  alias Orbital.CampaignEvidence.LinkCapacityReviewRows
  alias Orbital.CampaignEvidence.ManeuverReviewOperationalFeedback
  alias Orbital.CampaignEvidence.ObjectiveReviewRows
  alias Orbital.CampaignEvidence.OperatorReviewFeedbackRows
  alias Orbital.CampaignEvidence.RealizedFeedbackPressureEvents
  alias Orbital.CampaignEvidence.RefreshBudgetPressureEvents
  alias Orbital.CampaignEvidence.RefreshFreshnessPressureEvents
  alias Orbital.CampaignEvidence.ResourceProjectionReviewRows
  alias Orbital.CampaignEvidence.ScoreTermReviewRows
  alias Orbital.CampaignEvidence.SuppressionReviewRows

  def operational_timeline(%{"source_operational_timeline" => %{} = source} = row)
      when map_size(source) > 0 do
    {OperatorReviewFeedbackRows.operational_timeline_row(row), "source_operational_timeline"}
  end

  def operational_timeline(row),
    do: {OperatorReviewFeedbackRows.operational_timeline_row(row), "operational_timeline_review"}

  def candidate_diff(row), do: CandidateDiffPressureEvents.source(row)

  def refresh_budget(row), do: RefreshBudgetPressureEvents.source(row)

  def freshness(row), do: RefreshFreshnessPressureEvents.source(row)

  def command_window(row), do: CommandWindowOperationalFeedback.source(row)

  def maneuver_review(row), do: ManeuverReviewOperationalFeedback.source(row)

  def realized_feedback(row), do: RealizedFeedbackPressureEvents.source(row)

  def resource_projection(row), do: ResourceProjectionReviewRows.source(row)

  def link_capacity(row), do: LinkCapacityReviewRows.source(row)

  def contact_allocation(row), do: ContactAllocationReviewRows.source(row)

  def contact_allocation_capacity_pack(row),
    do: ContactAllocationReviewRows.capacity_pack_source(row)

  def contact_intent(row), do: ContactIntentReviewRows.source(row)

  def contact_intent_row(source, row), do: ContactIntentReviewRows.row(source, row)

  def contact_suppression(row), do: SuppressionReviewRows.contact_source(row)

  def resource_suppression(row), do: SuppressionReviewRows.resource_source(row)

  def objective_satisfaction(row), do: ObjectiveReviewRows.satisfaction_source(row)

  def flattened_objective_satisfaction(row),
    do: ObjectiveReviewRows.flattened_satisfaction_row(row)

  def objective_tradeoff(row), do: ObjectiveReviewRows.tradeoff_source(row)

  def constraint(row), do: ConstraintReviewRows.source(row)

  def flattened_constraint(row), do: ConstraintReviewRows.flattened_row(row)

  def score_term(row), do: ScoreTermReviewRows.source(row)
end
