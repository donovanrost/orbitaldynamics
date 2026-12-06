defmodule OrbitalDynamics.CampaignPlanner.OperationalFeedbackAggregation do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.{
    DirectOperationalFeedback,
    OperationalFeedbackSources
  }

  alias OrbitalDynamics.CampaignEvidence.Feedback.Normalization

  def prior_plan(prior_plan) do
    source_feedback =
      OperationalFeedbackSources.prior_plan_timeline_feedback_operational_feedback(prior_plan)

    planned_activity_feedback =
      OperationalFeedbackSources.prior_plan_planned_activity_operational_feedback(prior_plan)

    proposed_contact_feedback =
      OperationalFeedbackSources.prior_plan_proposed_contact_operational_feedback(prior_plan)

    realized_activity_feedback =
      OperationalFeedbackSources.prior_plan_realized_activity_operational_feedback(prior_plan)

    operational_timeline_feedback =
      OperationalFeedbackSources.prior_plan_operational_timeline_operational_feedback(prior_plan)

    command_window_feedback =
      OperationalFeedbackSources.prior_plan_command_window_operational_feedback(prior_plan)

    maneuver_review_feedback =
      OperationalFeedbackSources.prior_plan_maneuver_review_operational_feedback(prior_plan)

    scheduler_handoff_source_feedback =
      OperationalFeedbackSources.prior_plan_scheduler_handoff_source_operational_feedback(
        prior_plan
      )

    scheduler_handoff_feedback =
      OperationalFeedbackSources.prior_plan_scheduler_handoff_operational_feedback(prior_plan)

    operator_review_source_feedback =
      OperationalFeedbackSources.prior_plan_operator_review_source_operational_feedback(
        prior_plan
      )

    operator_review_feedback =
      OperationalFeedbackSources.prior_plan_operator_review_operational_feedback(prior_plan)

    direct_feedback = DirectOperationalFeedback.prior_plan_feedback(prior_plan)

    direct_feedback
    |> Normalization.normalize()
    |> then(&Normalization.merge(operator_review_feedback, &1))
    |> then(&Normalization.merge(operator_review_source_feedback, &1))
    |> then(&Normalization.merge(scheduler_handoff_feedback, &1))
    |> then(&Normalization.merge(scheduler_handoff_source_feedback, &1))
    |> then(&Normalization.merge(maneuver_review_feedback, &1))
    |> then(&Normalization.merge(command_window_feedback, &1))
    |> then(&Normalization.merge(operational_timeline_feedback, &1))
    |> then(&Normalization.merge(realized_activity_feedback, &1))
    |> then(&Normalization.merge(proposed_contact_feedback, &1))
    |> then(&Normalization.merge(planned_activity_feedback, &1))
    |> then(&Normalization.merge(source_feedback, &1))
  end

  def mission_state(mission_state, prior_plan, realized_activities_feedback) do
    mission_report_feedback =
      mission_state
      |> OperationalFeedbackSources.mission_state_timeline_feedback_report()
      |> Map.get("operational_feedback", %{})

    mission_planned_activity_feedback =
      OperationalFeedbackSources.mission_state_planned_activity_operational_feedback(
        mission_state
      )

    mission_proposed_contact_feedback =
      OperationalFeedbackSources.mission_state_proposed_contact_operational_feedback(
        mission_state
      )

    mission_realized_activity_feedback =
      OperationalFeedbackSources.mission_state_realized_activity_operational_feedback(
        mission_state,
        prior_plan
      )

    mission_operational_timeline_feedback =
      OperationalFeedbackSources.mission_state_operational_timeline_operational_feedback(
        mission_state
      )

    mission_command_window_feedback =
      OperationalFeedbackSources.mission_state_command_window_operational_feedback(mission_state)

    mission_maneuver_review_feedback =
      OperationalFeedbackSources.mission_state_maneuver_review_operational_feedback(mission_state)

    mission_scheduler_handoff_source_feedback =
      OperationalFeedbackSources.mission_state_scheduler_handoff_source_operational_feedback(
        mission_state
      )

    mission_scheduler_handoff_feedback =
      OperationalFeedbackSources.mission_state_scheduler_handoff_operational_feedback(
        mission_state
      )

    mission_operator_review_source_feedback =
      OperationalFeedbackSources.mission_state_operator_review_source_operational_feedback(
        mission_state
      )

    mission_operator_review_feedback =
      OperationalFeedbackSources.mission_state_operator_review_operational_feedback(mission_state)

    mission_direct_feedback = DirectOperationalFeedback.mission_state_feedback(mission_state)

    realized_activities_feedback
    |> then(&Normalization.merge(&1, mission_realized_activity_feedback))
    |> then(&Normalization.merge(&1, mission_planned_activity_feedback))
    |> then(&Normalization.merge(&1, mission_proposed_contact_feedback))
    |> then(&Normalization.merge(&1, mission_operational_timeline_feedback))
    |> then(&Normalization.merge(&1, mission_command_window_feedback))
    |> then(&Normalization.merge(&1, mission_maneuver_review_feedback))
    |> then(&Normalization.merge(&1, mission_scheduler_handoff_source_feedback))
    |> then(&Normalization.merge(&1, mission_scheduler_handoff_feedback))
    |> then(&Normalization.merge(&1, mission_operator_review_source_feedback))
    |> then(&Normalization.merge(&1, mission_operator_review_feedback))
    |> then(&Normalization.merge(&1, mission_report_feedback))
    |> then(&Normalization.merge(&1, mission_direct_feedback))
  end
end
