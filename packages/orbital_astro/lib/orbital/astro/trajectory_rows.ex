defmodule Orbital.Astro.Trajectory.Rows do
  @moduledoc "Native-endian elapsed seconds, inertial position (km) and velocity (km/s)."
  alias Orbital.Astro.Scenario
  @row 56
  def row_bytes, do: @row
  def count(duration, cadence), do: Scenario.last_sample_index(duration, cadence) + 1

  def pack(state, time) do
    {x, y, z} = state.position_km
    {u, v, w} = state.velocity_km_s

    <<time::float-native, x::float-native, y::float-native, z::float-native, u::float-native,
      v::float-native, w::float-native>>
  end

  def at(rows, index, template) do
    <<t::float-native, x::float-native, y::float-native, z::float-native, u::float-native,
      v::float-native, w::float-native>> = binary_part(rows, index * @row, @row)

    %{
      template
      | epoch: Orbital.Foundation.Epoch.add(template.epoch, t),
        position_km: {x, y, z},
        velocity_km_s: {u, v, w}
    }
  end
end
