defmodule OrbitalDynamics.CampaignPlanner.BranchRefreshPolicies do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.ScalarValues

  alias Orbital.Artifact.Encoding

  def resource_filter_policy(branch, defaults) do
    branch
    |> Map.get("events", [])
    |> Enum.map(&Encoding.stringify_keys/1)
    |> Enum.reduce(Map.get(defaults, "resource_filter_policy", %{}), fn
      %{"type" => "resource_margin_pressure", "resource_field" => "thermal_margin_c"} = event,
      policy ->
        put_numeric_policy_threshold(
          policy,
          "min_activity_thermal_margin_c",
          event["thermal_margin_c_threshold"]
        )

      _event, policy ->
        policy
    end)
  end

  def candidate_limit_policy(branch, defaults) do
    base_policy = Map.get(defaults, "candidate_limit_policy", %{})

    branch
    |> Map.get("events", [])
    |> Enum.map(&Encoding.stringify_keys/1)
    |> Enum.reduce(base_policy, fn
      %{"type" => "refresh_budget_pressure"} = event, policy ->
        case ScalarValues.numeric_or_nil(event["relaxed_max_candidate_activities"]) do
          value when is_number(value) and value > 0 ->
            relaxed_limit = ceil_count(value)

            current_limit =
              ScalarValues.numeric_or_nil(Map.get(policy, "max_candidate_activities"))

            if is_number(current_limit) and current_limit >= relaxed_limit do
              policy
            else
              Map.put(policy, "max_candidate_activities", relaxed_limit)
            end

          _value ->
            policy
        end

      _event, policy ->
        policy
    end)
  end

  defp put_numeric_policy_threshold(policy, key, value) do
    case ScalarValues.numeric_or_nil(value) do
      threshold when is_number(threshold) -> Map.put(policy, key, threshold)
      _value -> policy
    end
  end

  defp ceil_count(value) when is_integer(value), do: max(value, 0)
  defp ceil_count(value) when is_float(value), do: value |> Float.ceil() |> trunc() |> max(0)
end
