defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffStationThroughputFields do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.FeedbackNumericValues
  alias OrbitalDynamics.CampaignPlanner.ScalarValues
  alias OrbitalDynamics.CampaignPlanner.StrategyPolicyNormalization

  alias OrbitalDynamics.CampaignPlanner.TimelineDiffStationThroughputAmountFields

  def threshold(row, policy) do
    [
      row["station_throughput_feedback_threshold"],
      row["replacement_station_throughput_feedback_threshold"],
      get_in(row, ["replacement_activity_context", "station_throughput_feedback_threshold"]),
      get_in(row, [
        "replacement_activity_context",
        "throughput_model",
        "station_throughput_feedback_threshold"
      ]),
      row["source_station_throughput_feedback_threshold"],
      get_in(row, ["source_activity_context", "station_throughput_feedback_threshold"]),
      get_in(row, [
        "source_activity_context",
        "throughput_model",
        "station_throughput_feedback_threshold"
      ])
    ]
    |> Enum.map(&ScalarValues.numeric_or_nil(&1))
    |> Enum.find(&is_number/1)
    |> case do
      value when is_number(value) ->
        value

      _value ->
        StrategyPolicyNormalization.numeric_value(
          policy,
          "station_throughput_feedback_threshold",
          0.8
        )
    end
  end

  def factor(row) do
    [
      row["station_throughput_factor"],
      row["replacement_station_throughput_factor"],
      get_in(row, ["replacement_activity_context", "station_throughput_factor"]),
      get_in(row, [
        "replacement_activity_context",
        "throughput_model",
        "station_throughput_factor"
      ]),
      row["source_station_throughput_factor"],
      get_in(row, ["source_activity_context", "station_throughput_factor"]),
      get_in(row, ["source_activity_context", "throughput_model", "station_throughput_factor"])
    ]
    |> Enum.map(&ScalarValues.numeric_or_nil(&1))
    |> Enum.find(&is_number/1)
    |> case do
      value when is_number(value) ->
        FeedbackNumericValues.clamp_unit_interval(value)

      _value ->
        actual = actual_mb(row)
        expected = expected_mb(row)

        if is_number(actual) and is_number(expected) and expected > 0.0 do
          actual
          |> Kernel./(expected)
          |> FeedbackNumericValues.clamp_unit_interval()
        end
    end
  end

  def actual_mb(row) do
    TimelineDiffStationThroughputAmountFields.actual_mb(row)
  end

  def expected_mb(row) do
    TimelineDiffStationThroughputAmountFields.expected_mb(row)
  end
end
