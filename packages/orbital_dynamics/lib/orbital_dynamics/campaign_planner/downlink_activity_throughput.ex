defmodule OrbitalDynamics.CampaignPlanner.DownlinkActivityThroughput do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.ScalarValues

  def mb(activity) do
    activity_capacity =
      ScalarValues.numeric_or_nil(Map.get(activity, "capacity_adjusted_throughput_mb"))

    model_capacity =
      ScalarValues.numeric_or_nil(
        get_in(activity, ["throughput_model", "capacity_adjusted_throughput_mb"])
      )

    cond do
      is_number(activity_capacity) ->
        activity_capacity * 1.0

      is_number(model_capacity) ->
        model_capacity * 1.0

      true ->
        throughput_mb =
          ScalarValues.numeric_or_nil(Map.get(activity, "estimated_throughput_mb")) ||
            ScalarValues.numeric_or_nil(Map.get(activity, "planned_throughput_mb")) || 0.0

        station_capacity_fraction =
          ScalarValues.numeric_or_nil(
            get_in(activity, ["throughput_model", "station_capacity_fraction"])
          ) ||
            ScalarValues.numeric_or_nil(Map.get(activity, "station_capacity_fraction")) || 1.0

        throughput_mb * station_capacity_fraction
    end
  end
end
