defmodule OrbitalDynamics.CampaignPlanner.DownlinkCompletionCandidates do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.{
    ActivityIdentity,
    ActivityTiming,
    CollectionLatencyIdentity,
    DownlinkActivityNormalization,
    ScalarValues
  }

  def candidates(source_candidate_activities, event, request) do
    source_candidate_activities
    |> Enum.map(&Encoding.stringify_keys/1)
    |> Enum.map(&DownlinkActivityNormalization.normalize(&1))
    |> Enum.filter(&DownlinkActivityNormalization.downlink?(&1))
    |> Enum.filter(
      &ActivityTiming.within_remaining_horizon?(
        &1,
        request.remaining_horizon || default_strategy_horizon(request)
      )
    )
    |> Enum.filter(&event_match?(&1, event))
    |> Enum.sort_by(fn candidate ->
      {-candidate_score(candidate), ActivityTiming.activity_start(candidate),
       ActivityIdentity.activity_id(candidate)}
    end)
  end

  def event_match?(candidate, event) do
    station_id = DownlinkActivityNormalization.event_ground_station_id(event)
    scenario_id = Map.get(event, "scenario_id")
    starts_at_s = Map.get(event, "starts_at_s") || Map.get(event, "start_s")
    ends_at_s = Map.get(event, "ends_at_s") || Map.get(event, "end_s")
    window_selector? = event_window_selector?(event)

    (is_nil(station_id) or ActivityIdentity.ground_station_id(candidate) == station_id) and
      (is_nil(scenario_id) or candidate["scenario_id"] == scenario_id) and
      (not window_selector? or not is_number(starts_at_s) or
         ActivityTiming.activity_start(candidate) >= starts_at_s) and
      (not window_selector? or not is_number(ends_at_s) or
         ActivityTiming.activity_end(candidate) <= ends_at_s) and
      identity_match?(candidate, event)
  end

  defp event_window_selector?(%{"feedback_scope" => "timeline_diff"}), do: false
  defp event_window_selector?(_event), do: true

  defp default_strategy_horizon(request) do
    ActivityTiming.remaining_horizon(
      request.prior_plan,
      request.remaining_horizon,
      request.current_epoch_s
    )
  end

  defp candidate_score(candidate),
    do: ScalarValues.numeric_or_nil(Map.get(candidate, "score")) || 0.0

  defp identity_match?(candidate, event) do
    Enum.all?(
      [
        {CollectionLatencyIdentity.collection_keys(),
         CollectionLatencyIdentity.collection_keys()},
        {CollectionLatencyIdentity.payload_keys(), CollectionLatencyIdentity.payload_keys()},
        {CollectionLatencyIdentity.instrument_keys(),
         CollectionLatencyIdentity.instrument_keys()},
        {CollectionLatencyIdentity.product_keys(), CollectionLatencyIdentity.product_keys()}
      ],
      fn {event_keys, candidate_keys} ->
        event_values = CollectionLatencyIdentity.selector_values(event, event_keys)
        candidate_values = CollectionLatencyIdentity.selector_values(candidate, candidate_keys)

        event_values == [] or candidate_values == [] or
          Enum.any?(candidate_values, &(&1 in event_values))
      end
    )
  end
end
