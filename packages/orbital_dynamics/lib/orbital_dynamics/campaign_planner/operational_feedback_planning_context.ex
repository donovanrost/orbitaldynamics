defmodule OrbitalDynamics.CampaignPlanner.OperationalFeedbackPlanningContext do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.{
    BranchRefreshGroundNetwork,
    CommandActivityClassification,
    PriorActivityContext,
    RealizedFeedbackContext,
    ScalarValues
  }

  def ground_station_ids(mission_state, prior_plan) do
    mission_state_ids =
      [
        Map.get(mission_state, "ground_stations", []),
        Map.get(mission_state, "ground_network", [])
      ]
      |> List.flatten()
      |> Enum.map(&stringify_keys(&1))
      |> Enum.map(&ground_network_station_id(&1))

    plan_ids =
      [
        prior_plan_activities(prior_plan),
        prior_plan_candidate_activities(prior_plan),
        prior_plan_proposed_contacts(prior_plan)
      ]
      |> List.flatten()
      |> Enum.map(&stringify_keys(&1))
      |> Enum.map(&Map.get(&1, "ground_station_id"))

    (mission_state_ids ++ plan_ids)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.sort()
  end

  def command_activities(prior_plan) do
    prior_plan
    |> prior_plan_activities()
    |> Enum.map(&stringify_keys(&1))
    |> Enum.filter(&command_activity?(&1))
    |> sort_activities()
  end

  def maneuver_activities(prior_plan) do
    prior_plan
    |> prior_plan_activities()
    |> Enum.map(&stringify_keys(&1))
    |> Enum.filter(&maneuver_activity?(&1))
    |> sort_activities()
  end

  def target_ids(mission_state, prior_plan) do
    mission_target_ids =
      [
        Map.get(mission_state, "targets", []),
        Map.get(mission_state, "objectives", [])
      ]
      |> List.flatten()
      |> Enum.map(&stringify_keys(&1))
      |> Enum.map(&(Map.get(&1, "target_id") || Map.get(&1, "id")))

    plan_target_ids =
      [
        prior_plan_activities(prior_plan),
        prior_plan_candidate_activities(prior_plan)
      ]
      |> List.flatten()
      |> Enum.map(&stringify_keys(&1))
      |> Enum.map(&Map.get(&1, "target_id"))

    (mission_target_ids ++ plan_target_ids)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.sort()
  end

  def target_priorities(mission_state, prior_plan) do
    [
      Map.get(mission_state, "targets", []),
      Map.get(mission_state, "objectives", []),
      prior_plan_candidate_activities(prior_plan),
      prior_plan_activities(prior_plan)
    ]
    |> List.flatten()
    |> Enum.map(&stringify_keys(&1))
    |> Enum.reduce(%{}, fn item, acc ->
      target_id = Map.get(item, "target_id") || Map.get(item, "id")

      priority =
        numeric_or_nil(Map.get(item, "priority") || Map.get(item, "target_priority"))

      if target_id in [nil, ""] or not is_number(priority) do
        acc
      else
        Map.put_new(acc, target_id, priority)
      end
    end)
  end

  def maneuver_feedback_keys(activity) do
    [
      Map.get(activity, "id"),
      Map.get(activity, "activity_id"),
      Map.get(activity, "planned_activity_id"),
      RealizedFeedbackContext.explicit_timeline_id(activity),
      Map.get(activity, "scenario_id")
    ]
    |> RealizedFeedbackContext.identity_keys()
  end

  def maneuver_feedback_scope(activity, feedback_key) do
    cond do
      feedback_key == Map.get(activity, "id") -> "activity"
      feedback_key == Map.get(activity, "activity_id") -> "activity"
      feedback_key == Map.get(activity, "planned_activity_id") -> "planned_activity"
      feedback_key == RealizedFeedbackContext.explicit_timeline_id(activity) -> "timeline"
      feedback_key == Map.get(activity, "scenario_id") -> "scenario"
      true -> "unknown"
    end
  end

  def command_feedback_keys(activity) do
    [
      Map.get(activity, "id"),
      Map.get(activity, "activity_id"),
      Map.get(activity, "planned_activity_id"),
      RealizedFeedbackContext.explicit_timeline_id(activity),
      Map.get(activity, "scenario_id")
    ]
    |> RealizedFeedbackContext.identity_keys()
  end

  def command_feedback_scope(activity, feedback_key) do
    cond do
      feedback_key == RealizedFeedbackContext.explicit_timeline_id(activity) ->
        "timeline"

      feedback_key == Map.get(activity, "scenario_id") ->
        "scenario"

      true ->
        "activity"
    end
  end

  defp sort_activities(activities) do
    Enum.sort_by(activities, fn activity ->
      {Map.get(activity, "id") || Map.get(activity, "activity_id") || "",
       Map.get(activity, "scenario_id") || ""}
    end)
  end

  defp stringify_keys(value) do
    Encoding.stringify_keys(value)
  end

  defp ground_network_station_id(station) do
    BranchRefreshGroundNetwork.ground_network_station_id(station)
  end

  defp prior_plan_activities(prior_plan) do
    PriorActivityContext.activities(prior_plan)
  end

  defp prior_plan_candidate_activities(prior_plan) do
    PriorActivityContext.candidate_activities(prior_plan)
  end

  defp prior_plan_proposed_contacts(prior_plan) do
    PriorActivityContext.proposed_contacts(prior_plan)
  end

  defp command_activity?(activity) do
    CommandActivityClassification.command?(activity)
  end

  defp numeric_or_nil(value) do
    ScalarValues.numeric_or_nil(value)
  end

  defp maneuver_activity?(activity), do: activity["type"] in ["maneuver", "impulsive_burn"]
end
