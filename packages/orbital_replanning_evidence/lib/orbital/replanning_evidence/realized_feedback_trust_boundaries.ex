defmodule Orbital.ReplanningEvidence.RealizedFeedbackTrustBoundaries do
  @moduledoc false

  alias Orbital.{
    ReplanningEvidence.ContactThroughputFields,
    CampaignEvidence.DownlinkActivityNormalization,
    ReplanningEvidence.ObservationQualityValues,
    ReplanningEvidence.RealizedActivitySuccessValues,
    ReplanningEvidence.RealizedDownlinkDemandFeedback,
    CampaignEvidence.RealizedFeedbackContext,
    ReplanningEvidence.RealizedResourceFeedback
  }

  alias Orbital.CampaignEvidence.Feedback.TrustBoundaries

  def feedback_boundaries(realized_activities) do
    Enum.reduce(realized_activities, %{}, fn activity, boundaries ->
      activity_boundaries = TrustBoundaries.activity_boundaries(activity)

      if activity_boundaries == [] do
        boundaries
      else
        boundaries
        |> put_contact_feedback(activity, activity_boundaries)
        |> put_observation_feedback(activity, activity_boundaries)
        |> put_maneuver_feedback(activity, activity_boundaries)
        |> put_command_feedback(activity, activity_boundaries)
        |> put_resource_feedback(activity, activity_boundaries)
      end
    end)
  end

  defp put_contact_feedback(boundaries, activity, trust_boundaries) do
    station_id = Map.get(activity, "ground_station_id") || Map.get(activity, "station_id")

    boundaries =
      if present_key?(station_id) and
           feedback_present?(RealizedActivitySuccessValues.contact(activity)) do
        TrustBoundaries.put_boundary(
          boundaries,
          "contact_success_rate",
          station_id,
          trust_boundaries
        )
      else
        boundaries
      end

    boundaries =
      if present_key?(station_id) and
           feedback_present?(ContactThroughputFields.station_throughput_value(activity)) do
        TrustBoundaries.put_boundary(
          boundaries,
          "station_throughput_factor",
          station_id,
          trust_boundaries
        )
      else
        boundaries
      end

    case {DownlinkActivityNormalization.downlink?(activity),
          RealizedDownlinkDemandFeedback.realized_mb(activity)} do
      {true, demand} when is_number(demand) and demand > 0.0 ->
        TrustBoundaries.put_boundary(
          boundaries,
          "downlink_demand_mb",
          station_id || "default",
          trust_boundaries
        )

      _value ->
        boundaries
    end
  end

  defp put_observation_feedback(boundaries, activity, trust_boundaries) do
    target_id = Map.get(activity, "target_id")

    boundaries =
      [
        {"observation_success_rate", RealizedActivitySuccessValues.observation(activity)},
        {"image_quality_score", ObservationQualityValues.image_quality_score(activity)},
        {"image_quality_status", ObservationQualityValues.image_quality_status(activity)},
        {"image_quality_source", ObservationQualityValues.image_quality_source(activity)},
        {"cloud_cover_fraction", ObservationQualityValues.cloud_cover_fraction(activity)},
        {"blur_score", ObservationQualityValues.blur_score(activity)},
        {"target_priority_overrides", target_priority_override_value(activity)}
      ]
      |> Enum.reduce(boundaries, fn {field, feedback_value}, boundaries ->
        if present_key?(target_id) and not is_nil(feedback_value) do
          TrustBoundaries.put_boundary(boundaries, field, target_id, trust_boundaries)
        else
          boundaries
        end
      end)

    case RealizedDownlinkDemandFeedback.observation_mb(activity) do
      demand when is_number(demand) and demand > 0.0 ->
        TrustBoundaries.put_boundary(
          boundaries,
          "downlink_demand_mb",
          "default",
          trust_boundaries
        )

      _value ->
        boundaries
    end
  end

  defp put_maneuver_feedback(boundaries, activity, trust_boundaries) do
    activity_id = RealizedFeedbackContext.activity_id(activity)

    if present_key?(activity_id) and
         feedback_present?(RealizedActivitySuccessValues.maneuver(activity)) do
      TrustBoundaries.put_boundary(
        boundaries,
        "maneuver_success_rate",
        activity_id,
        trust_boundaries
      )
    else
      boundaries
    end
  end

  defp put_command_feedback(boundaries, activity, trust_boundaries) do
    activity_id = RealizedFeedbackContext.activity_id(activity)

    if present_key?(activity_id) and
         feedback_present?(RealizedActivitySuccessValues.command(activity)) do
      TrustBoundaries.put_boundary(
        boundaries,
        "command_success_rate",
        activity_id,
        trust_boundaries
      )
    else
      boundaries
    end
  end

  defp put_resource_feedback(boundaries, activity, trust_boundaries) do
    spacecraft_id = RealizedResourceFeedback.spacecraft_id(activity)

    if spacecraft_id in [nil, ""] do
      boundaries
    else
      boundaries =
        if RealizedResourceFeedback.activity_resource_margins(activity) == %{} do
          boundaries
        else
          TrustBoundaries.put_boundary(
            boundaries,
            "resource_margin_overrides",
            spacecraft_id,
            trust_boundaries
          )
        end

      if RealizedResourceFeedback.activity_resource_availability(activity) == %{} do
        boundaries
      else
        TrustBoundaries.put_boundary(
          boundaries,
          "resource_availability_overrides",
          spacecraft_id,
          trust_boundaries
        )
      end
    end
  end

  defp feedback_present?(value), do: not is_nil(value)

  defp present_key?(value), do: value not in [nil, ""]

  defp target_priority_override_value(%{"__realized_target_priority" => value})
       when is_number(value),
       do: max(value, 0.0)

  defp target_priority_override_value(_activity), do: nil
end
