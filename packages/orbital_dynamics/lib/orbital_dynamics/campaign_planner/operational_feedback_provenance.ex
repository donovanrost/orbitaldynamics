defmodule OrbitalDynamics.CampaignPlanner.OperationalFeedbackProvenance do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.{
    CandidateRefreshOperationalFeedback,
    DirectOperationalFeedback,
    OperationalFeedbackSourceMetadata,
    OperationalFeedbackSources,
    RealizedActivitiesFeedbackSource
  }

  @merge_order [
    "prior_plan.source_timeline_feedback_report.operational_feedback",
    "prior_plan.planned_activity",
    "prior_plan.proposed_contact",
    "prior_plan.realized_activity",
    "prior_plan.operational_timeline_report.rows",
    "prior_plan.command_window_report.rows",
    "prior_plan.maneuver_review_report.rows",
    "prior_plan.scheduler_handoff_manifest.rows.source_operational_feedback",
    "prior_plan.scheduler_handoff_manifest.rows.source_review_row",
    "prior_plan.operator_review_package.rows.source_operational_feedback",
    "prior_plan.operator_review_package.rows",
    "prior_plan.operational_feedback",
    "mission_state.realized_activities",
    "mission_state.realized_activity",
    "mission_state.planned_activity",
    "mission_state.proposed_contact",
    "mission_state.operational_timeline_report.rows",
    "mission_state.command_window_report.rows",
    "mission_state.maneuver_review_report.rows",
    "mission_state.scheduler_handoff_manifest.rows.source_operational_feedback",
    "mission_state.scheduler_handoff_manifest.rows.source_review_row",
    "mission_state.operator_review_package.rows.source_operational_feedback",
    "mission_state.operator_review_package.rows",
    "mission_state.timeline_feedback_report.operational_feedback",
    "mission_state.operational_feedback",
    "request.candidate_refresh.operational_feedback",
    "request.operational_feedback"
  ]

  def build(
        prior_plan,
        mission_state,
        candidate_refresh,
        explicit_operational_feedback,
        realized_activities_operational_feedback,
        operational_feedback
      ) do
    prior_source_feedback =
      OperationalFeedbackSources.prior_plan_timeline_feedback_operational_feedback(prior_plan)

    prior_planned_activity_feedback =
      OperationalFeedbackSources.prior_plan_planned_activity_operational_feedback(prior_plan)

    prior_proposed_contact_feedback =
      OperationalFeedbackSources.prior_plan_proposed_contact_operational_feedback(prior_plan)

    prior_realized_activity_feedback =
      OperationalFeedbackSources.prior_plan_realized_activity_operational_feedback(prior_plan)

    prior_operational_timeline_feedback =
      OperationalFeedbackSources.prior_plan_operational_timeline_operational_feedback(prior_plan)

    prior_command_window_feedback =
      OperationalFeedbackSources.prior_plan_command_window_operational_feedback(prior_plan)

    prior_maneuver_review_feedback =
      OperationalFeedbackSources.prior_plan_maneuver_review_operational_feedback(prior_plan)

    prior_scheduler_handoff_source_feedback =
      OperationalFeedbackSources.prior_plan_scheduler_handoff_source_operational_feedback(
        prior_plan
      )

    prior_scheduler_handoff_feedback =
      OperationalFeedbackSources.prior_plan_scheduler_handoff_operational_feedback(prior_plan)

    prior_operator_review_source_feedback =
      OperationalFeedbackSources.prior_plan_operator_review_source_operational_feedback(
        prior_plan
      )

    prior_operator_review_feedback =
      OperationalFeedbackSources.prior_plan_operator_review_operational_feedback(prior_plan)

    mission_source_feedback =
      OperationalFeedbackSources.mission_state_timeline_feedback_operational_feedback(
        mission_state
      )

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

    prior_feedback = DirectOperationalFeedback.prior_plan_feedback(prior_plan)

    mission_feedback =
      DirectOperationalFeedback.mission_state_feedback(mission_state)

    candidate_refresh_feedback =
      CandidateRefreshOperationalFeedback.feedback(candidate_refresh)

    realized_activities = Map.get(mission_state, "realized_activities", [])

    sources =
      [
        source(
          "prior_plan.source_timeline_feedback_report.operational_feedback",
          prior_source_feedback,
          OperationalFeedbackSources.prior_plan_timeline_feedback_source_metadata(prior_plan)
        ),
        source(
          "prior_plan.planned_activity",
          prior_planned_activity_feedback,
          OperationalFeedbackSources.prior_plan_planned_activity_source_metadata(prior_plan)
        ),
        source(
          "prior_plan.proposed_contact",
          prior_proposed_contact_feedback,
          OperationalFeedbackSources.prior_plan_proposed_contact_source_metadata(prior_plan)
        ),
        source(
          "prior_plan.realized_activity",
          prior_realized_activity_feedback,
          OperationalFeedbackSources.prior_plan_realized_activity_source_metadata(prior_plan)
        ),
        source(
          "prior_plan.operational_timeline_report.rows",
          prior_operational_timeline_feedback,
          OperationalFeedbackSources.prior_plan_operational_timeline_source_metadata(prior_plan)
        ),
        source(
          "prior_plan.command_window_report.rows",
          prior_command_window_feedback,
          OperationalFeedbackSources.prior_plan_command_window_source_metadata(prior_plan)
        ),
        source(
          "prior_plan.maneuver_review_report.rows",
          prior_maneuver_review_feedback,
          OperationalFeedbackSources.prior_plan_maneuver_review_source_metadata(prior_plan)
        ),
        replay_source(
          "prior_plan.scheduler_handoff_manifest.rows.source_operational_feedback",
          prior_scheduler_handoff_source_feedback,
          OperationalFeedbackSources.prior_plan_scheduler_handoff_source_operational_feedback_metadata(
            prior_plan
          ),
          OperationalFeedbackSources.prior_plan_scheduler_handoff_all_operational_feedback_rows(
            prior_plan
          )
        ),
        source(
          "prior_plan.scheduler_handoff_manifest.rows.source_review_row",
          prior_scheduler_handoff_feedback,
          OperationalFeedbackSources.prior_plan_scheduler_handoff_source_review_metadata(
            prior_plan
          )
        ),
        replay_source(
          "prior_plan.operator_review_package.rows.source_operational_feedback",
          prior_operator_review_source_feedback,
          OperationalFeedbackSources.prior_plan_operator_review_source_operational_feedback_metadata(
            prior_plan
          ),
          OperationalFeedbackSources.prior_plan_operator_review_all_operational_feedback_rows(
            prior_plan
          )
        ),
        source(
          "prior_plan.operator_review_package.rows",
          prior_operator_review_feedback,
          OperationalFeedbackSources.prior_plan_operator_review_source_metadata(prior_plan)
        ),
        source(
          "prior_plan.operational_feedback",
          prior_feedback,
          DirectOperationalFeedback.prior_plan_metadata(prior_plan)
        ),
        RealizedActivitiesFeedbackSource.source(
          realized_activities,
          realized_activities_operational_feedback,
          prior_plan
        ),
        source(
          "mission_state.realized_activity",
          mission_realized_activity_feedback,
          OperationalFeedbackSources.mission_state_realized_activity_source_metadata(
            mission_state,
            prior_plan
          )
        ),
        source(
          "mission_state.planned_activity",
          mission_planned_activity_feedback,
          OperationalFeedbackSources.mission_state_planned_activity_source_metadata(mission_state)
        ),
        source(
          "mission_state.proposed_contact",
          mission_proposed_contact_feedback,
          OperationalFeedbackSources.mission_state_proposed_contact_source_metadata(mission_state)
        ),
        source(
          "mission_state.operational_timeline_report.rows",
          mission_operational_timeline_feedback,
          OperationalFeedbackSources.mission_state_operational_timeline_source_metadata(
            mission_state
          )
        ),
        source(
          "mission_state.command_window_report.rows",
          mission_command_window_feedback,
          OperationalFeedbackSources.mission_state_command_window_source_metadata(mission_state)
        ),
        source(
          "mission_state.maneuver_review_report.rows",
          mission_maneuver_review_feedback,
          OperationalFeedbackSources.mission_state_maneuver_review_source_metadata(mission_state)
        ),
        replay_source(
          "mission_state.scheduler_handoff_manifest.rows.source_operational_feedback",
          mission_scheduler_handoff_source_feedback,
          OperationalFeedbackSources.mission_state_scheduler_handoff_source_operational_feedback_metadata(
            mission_state
          ),
          OperationalFeedbackSources.mission_state_scheduler_handoff_all_operational_feedback_rows(
            mission_state
          )
        ),
        source(
          "mission_state.scheduler_handoff_manifest.rows.source_review_row",
          mission_scheduler_handoff_feedback,
          OperationalFeedbackSources.mission_state_scheduler_handoff_source_review_metadata(
            mission_state
          )
        ),
        replay_source(
          "mission_state.operator_review_package.rows.source_operational_feedback",
          mission_operator_review_source_feedback,
          OperationalFeedbackSources.mission_state_operator_review_source_operational_feedback_metadata(
            mission_state
          ),
          OperationalFeedbackSources.mission_state_operator_review_all_operational_feedback_rows(
            mission_state
          )
        ),
        source(
          "mission_state.operator_review_package.rows",
          mission_operator_review_feedback,
          OperationalFeedbackSources.mission_state_operator_review_source_metadata(mission_state)
        ),
        source(
          "mission_state.timeline_feedback_report.operational_feedback",
          mission_source_feedback,
          OperationalFeedbackSources.mission_state_timeline_feedback_source_metadata(
            mission_state
          )
        ),
        source(
          "mission_state.operational_feedback",
          mission_feedback,
          DirectOperationalFeedback.mission_state_metadata(mission_state)
        ),
        source(
          "request.candidate_refresh.operational_feedback",
          candidate_refresh_feedback,
          CandidateRefreshOperationalFeedback.metadata(candidate_refresh)
        ),
        source("request.operational_feedback", explicit_operational_feedback)
      ]
      |> Enum.reject(&is_nil/1)

    input_keys = OperationalFeedbackSourceMetadata.data_keys(operational_feedback)

    {effective_sources, overridden_sources} =
      OperationalFeedbackSourceMetadata.resolution(sources, input_keys)

    %{
      "model" => "deterministic_merge_explicit_overrides_mission_state_overrides_prior_plan",
      "merge_order" => @merge_order,
      "input_keys" => input_keys,
      "effective_sources" => effective_sources,
      "overridden_sources" => overridden_sources,
      "source_count" => length(sources),
      "sources" => sources,
      "explicit_request_override" =>
        OperationalFeedbackSourceMetadata.override?(explicit_operational_feedback)
    }
  end

  defp source(source, feedback, extra \\ %{}),
    do: OperationalFeedbackSourceMetadata.source(source, feedback, extra)

  defp replay_source(source, feedback, extra, rows) do
    OperationalFeedbackSourceMetadata.replay_source(source, feedback, extra, rows)
  end
end
