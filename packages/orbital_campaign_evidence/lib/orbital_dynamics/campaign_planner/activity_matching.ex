defmodule OrbitalDynamics.CampaignPlanner.ActivityMatching do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  def planned_activities_grouped_by_id(prior_plan) do
    prior_plan
    |> Map.get("activities", [])
    |> Enum.map(&Encoding.stringify_keys/1)
    |> Enum.group_by(& &1["id"])
  end

  def unique_planned_activity_for_realized(realized, planned_by_id, type) do
    unique_matching_activity_for_realized(realized, planned_by_id, [type], &(&1["type"] == type))
  end

  def unique_matching_activity_for_realized(
        realized,
        planned_by_id,
        realized_types,
        match?
      ) do
    realized_type = Map.get(realized, "type") || Map.get(realized, "activity_type")
    matches = Map.get(planned_by_id, realized["id"], [])
    matching_activities = Enum.filter(matches, match?)

    cond do
      realized_type in realized_types ->
        single_planned_activity(matching_activities)

      is_nil(realized_type) ->
        case matches do
          [planned] -> if match?.(planned), do: planned
          _matches -> nil
        end

      true ->
        nil
    end
  end

  defp single_planned_activity([planned]), do: planned
  defp single_planned_activity(_matches), do: nil
end
