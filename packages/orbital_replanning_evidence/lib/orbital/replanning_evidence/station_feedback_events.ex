defmodule Orbital.ReplanningEvidence.StationFeedbackEvents do
  @moduledoc false

  import Orbital.ReplanningEvidence.PressureSupport,
    only: [low_feedback_factor?: 2, operational_feedback_event: 4]

  # kind => event type, the event's factor field, and the operational-feedback field it reads
  @kinds %{
    station_throughput: {"station_throughput_feedback", "station_throughput_factor"},
    contact_success: {"contact_success_feedback", "contact_success_rate"}
  }
  @factor_fields %{
    station_throughput: "station_throughput_factor",
    contact_success: "contact_success_factor"
  }

  def station_throughput(factors, station_ids, threshold, horizon_end_s, trust_boundary)
      when is_map(factors),
      do:
        events(
          :station_throughput,
          factors,
          station_ids,
          threshold,
          {horizon_end_s, trust_boundary}
        )

  def contact_success(factors, station_ids, threshold, horizon_end_s, trust_boundary)
      when is_map(factors),
      do:
        events(:contact_success, factors, station_ids, threshold, {horizon_end_s, trust_boundary})

  defp events(kind, factors, station_ids, threshold, window) do
    factor_field = Map.fetch!(@factor_fields, kind)

    factors
    |> Enum.flat_map(fn
      {"default", factor} ->
        if low_feedback_factor?(factor, threshold),
          do: [event(kind, nil, factor, "default", window)],
          else: []

      {station_id, factor} ->
        if station_id in station_ids and low_feedback_factor?(factor, threshold),
          do: [event(kind, station_id, factor, "station", window)],
          else: []
    end)
    |> Enum.sort_by(&{Map.get(&1, "ground_station_id", ""), &1[factor_field]})
  end

  defp event(kind, station_id, factor, scope, {horizon_end_s, trust_boundary}) do
    {type, field} = Map.fetch!(@kinds, kind)

    operational_feedback_event(
      type,
      field,
      %{
        Map.fetch!(@factor_fields, kind) => factor |> max(0.0) |> min(1.0),
        "ground_station_id" => station_id
      },
      %{
        scope: scope,
        key: station_id,
        horizon_end_s: horizon_end_s,
        trust_boundary: trust_boundary
      }
    )
  end
end
