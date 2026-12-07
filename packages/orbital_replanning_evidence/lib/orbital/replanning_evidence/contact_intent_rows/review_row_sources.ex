defmodule Orbital.ReplanningEvidence.ContactIntentRows.ReviewRowSources do
  @moduledoc false

  alias Orbital.ReplanningEvidence.CandidateDiffPressureEvents
  alias Orbital.ReplanningEvidence.CommandWindowOperationalFeedback
  alias Orbital.ReplanningEvidence.ConstraintReviewRows
  alias Orbital.ReplanningEvidence.ContactAllocationReviewRows
  alias Orbital.ReplanningEvidence.ContactIntentRows.ReviewRows, as: ContactIntentReviewRows
  alias Orbital.ReplanningEvidence.LinkCapacityReviewRows
  alias Orbital.ReplanningEvidence.ManeuverReviewOperationalFeedback
  alias Orbital.ReplanningEvidence.ObjectiveReviewRows
  alias Orbital.ReplanningEvidence.OperatorReviewFeedbackRows
  alias Orbital.ReplanningEvidence.RealizedFeedbackPressureEvents
  alias Orbital.ReplanningEvidence.RefreshBudgetPressureEvents
  alias Orbital.ReplanningEvidence.RefreshFreshnessPressureEvents
  alias Orbital.ReplanningEvidence.ResourceProjectionReviewRows
  alias Orbital.ReplanningEvidence.ScoreTermReviewRows
  alias Orbital.ReplanningEvidence.SuppressionReviewRows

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
