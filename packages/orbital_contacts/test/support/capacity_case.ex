defmodule Orbital.Contacts.CapacityCase do
  @moduledoc false

  def ground(count) do
    stations = for i <- 1..count, do: "station_#{i}"

    contacts =
      for station <- stations,
          {name, start, stop, score} <- [
            {"primary", 100, 160, 10},
            {"secondary", 110, 150, 8},
            {"overflow", 120, 155, 8}
          ] do
        %{
          id: "#{station}_#{name}",
          type: :downlink,
          scenario_id: :leo_1,
          ground_station_id: station,
          spacecraft_id: "#{station}_sat",
          starts_at_s: start * 1.0,
          ends_at_s: stop * 1.0,
          score: score * 1.0,
          required_capacity_fraction: 0.25
        }
      end

    network =
      for station <- stations do
        %{
          id: "#{station}_calendar",
          ground_station_id: station,
          status: :available,
          availability: :reduced_capacity,
          starts_at_s: 90.0,
          ends_at_s: 170.0,
          capacity_fraction: 0.5,
          provenance: %{
            source: :station_calendar_provider,
            provider_id: :ops_calendar,
            trust_boundary: :operator_declared_station_calendar
          }
        }
      end

    {contacts, network}
  end
end
