defmodule Orbital.ReplanningEvidence.RealizedActivitiesOperationalFeedback do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias Orbital.CampaignEvidence.Feedback.Validation

  alias Orbital.{
    ReplanningEvidence.ContactThroughputFields,
    ReplanningEvidence.ObservationQualityValues,
    CampaignEvidence.PriorActivityContext,
    ReplanningEvidence.RealizedActivitySuccessValues,
    ReplanningEvidence.RealizedDownlinkDemandFeedback,
    ReplanningEvidence.RealizedFeedbackAggregation,
    ReplanningEvidence.RealizedFeedbackRows,
    ReplanningEvidence.RealizedResourceFeedback
  }

  def feedback(mission_state, prior_plan) do
    raw_realized_activities =
      mission_state
      |> Map.get("realized_activities", [])
      |> Enum.map(&Encoding.stringify_keys(&1))

    feedback_realized_activities =
      Enum.reject(raw_realized_activities, &Validation.invalid_realized_input?(&1))

    realized_activities =
      feedback_realized_activities
      |> PriorActivityContext.enrich(prior_plan)

    realized_contacts =
      Enum.filter(realized_activities, &RealizedFeedbackRows.realized_contact?(&1))

    realized_observations =
      Enum.filter(realized_activities, &RealizedFeedbackRows.realized_observation?(&1))

    realized_maneuvers =
      Enum.filter(realized_activities, &RealizedFeedbackRows.realized_maneuver?(&1))

    realized_commands =
      Enum.filter(realized_activities, &RealizedFeedbackRows.realized_command?(&1))

    %{
      "contact_success_rate" =>
        RealizedFeedbackAggregation.station_average(
          realized_contacts,
          &RealizedActivitySuccessValues.contact/1
        ),
      "observation_success_rate" =>
        RealizedFeedbackAggregation.target_average(
          realized_observations,
          &RealizedActivitySuccessValues.observation/1
        ),
      "image_quality_score" =>
        RealizedFeedbackAggregation.target_average(
          realized_observations,
          &ObservationQualityValues.image_quality_score/1
        ),
      "image_quality_status" =>
        RealizedFeedbackAggregation.target_text(
          realized_observations,
          &ObservationQualityValues.image_quality_status/1
        ),
      "image_quality_source" =>
        RealizedFeedbackAggregation.target_text(
          realized_observations,
          &ObservationQualityValues.image_quality_source/1
        ),
      "cloud_cover_fraction" =>
        RealizedFeedbackAggregation.target_average(
          realized_observations,
          &ObservationQualityValues.cloud_cover_fraction/1
        ),
      "blur_score" =>
        RealizedFeedbackAggregation.target_average(
          realized_observations,
          &ObservationQualityValues.blur_score/1
        ),
      "maneuver_success_rate" =>
        RealizedFeedbackAggregation.activity_average(
          realized_maneuvers,
          &RealizedActivitySuccessValues.maneuver/1
        ),
      "command_success_rate" =>
        RealizedFeedbackAggregation.activity_average(
          realized_commands,
          &RealizedActivitySuccessValues.command/1
        ),
      "station_throughput_factor" =>
        RealizedFeedbackAggregation.station_average(
          realized_contacts,
          &ContactThroughputFields.station_throughput_value/1
        ),
      "downlink_demand_mb" =>
        RealizedDownlinkDemandFeedback.merge_feedback(
          RealizedDownlinkDemandFeedback.observation_feedback(realized_observations),
          RealizedDownlinkDemandFeedback.station_feedback(realized_contacts)
        ),
      "downlink_demand_sources" =>
        RealizedDownlinkDemandFeedback.merge_source_feedback(
          RealizedDownlinkDemandFeedback.observation_sources(realized_observations),
          RealizedDownlinkDemandFeedback.station_sources(realized_contacts)
        ),
      "target_priority_overrides" =>
        RealizedFeedbackAggregation.target_priority_average(realized_observations),
      "resource_margin_overrides" =>
        RealizedResourceFeedback.margin_feedback(feedback_realized_activities),
      "resource_availability_overrides" =>
        RealizedResourceFeedback.availability_feedback(feedback_realized_activities)
    }
  end
end
