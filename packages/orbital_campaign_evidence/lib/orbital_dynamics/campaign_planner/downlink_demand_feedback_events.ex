defmodule OrbitalDynamics.CampaignPlanner.DownlinkDemandFeedbackEvents do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignEvidence.Feedback.TrustBoundaries

  def events(
        demands,
        demand_sources,
        station_ids,
        threshold_mb,
        horizon_end_s,
        trust_boundary
      )
      when is_map(demands) do
    demands
    |> Enum.flat_map(fn
      {"default", required_downlink_mb} ->
        if downlink_demand_relevant?(required_downlink_mb, threshold_mb) do
          [
            event(
              nil,
              required_downlink_mb,
              "default",
              demand_sources_for(demand_sources, "default"),
              horizon_end_s,
              trust_boundary
            )
          ]
        else
          []
        end

      {station_id, required_downlink_mb} ->
        if station_id in station_ids and
             downlink_demand_relevant?(required_downlink_mb, threshold_mb) do
          [
            event(
              station_id,
              required_downlink_mb,
              "station",
              demand_sources_for(demand_sources, station_id),
              horizon_end_s,
              trust_boundary
            )
          ]
        else
          []
        end
    end)
    |> Enum.sort_by(&{Map.get(&1, "ground_station_id", ""), &1["required_downlink_mb"]})
  end

  defp demand_sources_for(%{} = demand_sources, key) do
    encoded_key = Encoding.encode_value(key)

    Map.get(demand_sources, encoded_key, Map.get(demand_sources, key, []))
  end

  defp demand_sources_for(_demand_sources, _key), do: []

  defp source_list(sources) do
    sources
    |> List.wrap()
    |> Enum.map(&Encoding.encode_value(&1))
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.sort()
    |> case do
      [] -> nil
      source_list -> source_list
    end
  end

  defp downlink_demand_relevant?(required_downlink_mb, threshold_mb)
       when is_number(required_downlink_mb) and is_number(threshold_mb),
       do: required_downlink_mb > threshold_mb

  defp downlink_demand_relevant?(required_downlink_mb, _threshold_mb)
       when is_number(required_downlink_mb),
       do: required_downlink_mb > 0.0

  defp downlink_demand_relevant?(_required_downlink_mb, _threshold_mb), do: false

  defp event(
         station_id,
         required_downlink_mb,
         source_scope,
         demand_sources,
         horizon_end_s,
         trust_boundary
       ) do
    %{
      "type" => "downlink_demand_feedback",
      "required_downlink_mb" => required_downlink_mb |> max(0.0),
      "feedback_source" => "operational_feedback.downlink_demand_mb",
      "feedback_scope" => source_scope,
      "downlink_demand_sources" => source_list(demand_sources),
      "starts_at_s" => 0.0,
      "ends_at_s" => horizon_end_s,
      "ground_station_id" => station_id,
      "trust_boundary" =>
        feedback_event_trust_boundary(
          trust_boundary,
          "downlink_demand_mb",
          station_id || "default"
        )
    }
    |> Encoding.compact_map()
  end

  defp feedback_event_trust_boundary(trust_boundary, field, key) do
    TrustBoundaries.event_boundary(trust_boundary, field, key)
  end
end
