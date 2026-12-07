defmodule Orbital.ReplanningEvidence.RealizedFeedbackRows do
  @moduledoc false

  alias Orbital.ReplanningEvidence.ObservationQualityValues
  alias Orbital.ReplanningEvidence.RealizedDownlinkDemandFeedback

  alias Orbital.{
    ReplanningEvidence.CommandActivityClassification,
    ReplanningEvidence.ContactThroughputFields,
    CampaignEvidence.DownlinkActivityNormalization,
    ReplanningEvidence.FeedbackNumericValues,
    ReplanningEvidence.ManeuverReviewExecutionUncertainty,
    ReplanningEvidence.RealizedActivitySuccessValues,
    CampaignEvidence.RealizedFeedbackContext
  }

  def realized_contact?(activity) do
    type = Map.get(activity, "type") || Map.get(activity, "activity_type")

    (type in ["downlink", "contact", "planned_contact"] or
       DownlinkActivityNormalization.downlink?(activity) or
       Map.has_key?(activity, "ground_station_id") or Map.has_key?(activity, "station_id")) and
      (not is_nil(RealizedActivitySuccessValues.contact(activity)) or
         not is_nil(station_throughput_value(activity)))
  end

  def realized_observation?(activity) do
    type = Map.get(activity, "type") || Map.get(activity, "activity_type")

    type == "observe" and
      (Map.get(activity, "target_id") || Map.get(activity, "id")) not in [nil, ""] and
      (not is_nil(RealizedActivitySuccessValues.observation(activity)) or
         not is_nil(ObservationQualityValues.image_quality_score(activity)) or
         not is_nil(ObservationQualityValues.image_quality_status(activity)) or
         not is_nil(ObservationQualityValues.image_quality_source(activity)) or
         not is_nil(ObservationQualityValues.cloud_cover_fraction(activity)) or
         not is_nil(ObservationQualityValues.blur_score(activity)) or
         not is_nil(RealizedDownlinkDemandFeedback.observation_mb(activity)) or
         not is_nil(target_priority_override_value(activity)))
  end

  def realized_maneuver?(activity) do
    type = Map.get(activity, "type") || Map.get(activity, "activity_type")

    (type in ["maneuver", "impulsive_burn"] or Map.has_key?(activity, "maneuver_success") or
       Map.has_key?(activity, "maneuver_result")) and
      activity_id(activity) not in [nil, ""] and
      not is_nil(RealizedActivitySuccessValues.maneuver(activity))
  end

  def realized_command?(activity) do
    CommandActivityClassification.command?(activity) and activity_id(activity) not in [nil, ""] and
      not is_nil(RealizedActivitySuccessValues.command(activity))
  end

  def operator_review_contact?(row) do
    usable?(row) and
      (realized_contact?(row) or
         (activity_id(row) not in [nil, ""] and
            (Map.get(row, "ground_station_id") || Map.get(row, "station_id")) not in [nil, ""] and
            not is_nil(unit_interval(row["contact_success_factor"]))))
  end

  def operator_review_observation?(row) do
    usable?(row) and
      (realized_observation?(row) or
         ((Map.get(row, "target_id") || Map.get(row, "id")) not in [nil, ""] and
            not is_nil(unit_interval(row["observation_success_factor"]))))
  end

  def operator_review_command?(row) do
    usable?(row) and
      (realized_command?(row) or
         (activity_id(row) not in [nil, ""] and
            not is_nil(unit_interval(row["command_success_factor"]))))
  end

  def operator_review_maneuver?(row) do
    usable?(row) and
      (realized_maneuver?(row) or
         (activity_id(row) not in [nil, ""] and
            (not is_nil(unit_interval(row["maneuver_success_factor"])) or
               ManeuverReviewExecutionUncertainty.entry(row) != %{})))
  end

  def operator_review_usable?(row), do: usable?(row)

  defp usable?(%{"_operator_review_invalid_realized_feedback_input" => true}), do: false
  defp usable?(%{"_operator_review_invalid_activity_input" => true}), do: false

  defp usable?(%{"_operator_review_match_strategy" => "ambiguous_timeline_id"}), do: false

  defp usable?(%{"_operator_review_realized_match_count" => count})
       when is_integer(count) and count > 1,
       do: false

  defp usable?(%{"_operator_review_feedback_status" => status})
       when status in ["planned_only", "realized_only"],
       do: false

  defp usable?(_row), do: true

  defp activity_id(row),
    do: RealizedFeedbackContext.activity_id(row)

  defp unit_interval(value),
    do: FeedbackNumericValues.unit_interval_number_or_nil(value)

  defp station_throughput_value(activity) do
    ContactThroughputFields.station_throughput_value(activity)
  end

  defp target_priority_override_value(%{"__realized_target_priority" => value})
       when is_number(value),
       do: max(value, 0.0)

  defp target_priority_override_value(_activity), do: nil
end
