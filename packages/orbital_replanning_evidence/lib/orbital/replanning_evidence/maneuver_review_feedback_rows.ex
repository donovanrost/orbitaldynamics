defmodule Orbital.ReplanningEvidence.ManeuverReviewFeedbackRows do
  @moduledoc false

  alias Orbital.{
    ReplanningEvidence.FeedbackNumericValues,
    ReplanningEvidence.RealizedActivitySuccessValues,
    CampaignEvidence.RealizedFeedbackContext
  }

  def normalize(row) do
    row =
      if Map.has_key?(row, "activity_id") or row["maneuver_id"] in [nil, ""] do
        row
      else
        Map.put(row, "activity_id", row["maneuver_id"])
      end

    if Map.has_key?(row, "type") or row["maneuver_type"] in [nil, ""] do
      row
    else
      Map.put(row, "type", row["maneuver_type"])
    end
  end

  def feedback_row?(row) do
    maneuver_activity?(row) and RealizedFeedbackContext.activity_id(row) not in [nil, ""] and
      not is_nil(success_value(row))
  end

  def success_value(row) do
    case FeedbackNumericValues.unit_interval_number_or_nil(row["maneuver_success_factor"]) do
      value when is_number(value) -> value
      _value -> RealizedActivitySuccessValues.maneuver(row)
    end
  end

  defp maneuver_activity?(activity), do: activity["type"] in ["maneuver", "impulsive_burn"]
end
