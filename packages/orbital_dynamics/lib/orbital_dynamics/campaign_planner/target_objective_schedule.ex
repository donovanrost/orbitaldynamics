defmodule OrbitalDynamics.CampaignPlanner.TargetObjectiveSchedule do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.{
    PriorActivityContext,
    TargetObjectiveRealizedObservations,
    UrgentTargetCandidateWindows
  }

  def scheduled_counts(prior_plan, mission_state) do
    missed_by_target =
      mission_state
      |> TargetObjectiveRealizedObservations.events(prior_plan)
      |> Enum.map(& &1["target_id"])
      |> Enum.reject(&(&1 in [nil, ""]))
      |> Enum.frequencies()

    prior_plan
    |> Map.get("activities", [])
    |> Enum.map(&Encoding.stringify_keys/1)
    |> Enum.filter(&(&1["type"] == "observe"))
    |> Enum.map(& &1["target_id"])
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.frequencies()
    |> Map.new(fn {target_id, count} ->
      {target_id, max(count - Map.get(missed_by_target, target_id, 0), 0)}
    end)
  end

  def scheduled_count(objective, prior_plan, mission_state, scheduled_target_counts) do
    target_id = Map.get(objective, "target_id") || Map.get(objective, "id")

    if scoped_objective?(objective) do
      missed_ids =
        mission_state
        |> TargetObjectiveRealizedObservations.events(prior_plan)
        |> Enum.filter(&activity_match?(&1, objective))
        |> Enum.map(& &1["id"])
        |> Enum.reject(&(&1 in [nil, ""]))
        |> MapSet.new()

      prior_plan
      |> PriorActivityContext.activities()
      |> Enum.map(&Encoding.stringify_keys/1)
      |> Enum.reject(&MapSet.member?(missed_ids, &1["id"]))
      |> Enum.count(&activity_match?(&1, objective))
    else
      Map.get(scheduled_target_counts, target_id, 0)
    end
  end

  def scoped_observation_count(activities, event) do
    activities
    |> Enum.map(&Encoding.stringify_keys/1)
    |> Enum.count(&activity_match?(&1, event))
  end

  def activity_match?(activity, objective) do
    target_id = Map.get(objective, "target_id") || Map.get(objective, "id")

    activity["type"] == "observe" and
      (is_nil(target_id) or activity["target_id"] == target_id) and
      UrgentTargetCandidateWindows.spacecraft_match?(activity, objective) and
      UrgentTargetCandidateWindows.window_match?(activity, objective)
  end

  defp scoped_objective?(objective) do
    Enum.any?(
      ["scenario_id", "starts_at_s", "start_s", "ends_at_s", "end_s"],
      &Map.has_key?(objective, &1)
    )
  end
end
