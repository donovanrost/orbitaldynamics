defmodule Orbital.Astro.Propagators.J2.Batch do
  @moduledoc false
  alias Orbital.Astro.Propagators.Numerical.Gravity
  alias Orbital.Astro.Scenario

  @nifs [loaded: 0, integrate: 5]
  @row 56
  def load(path), do: :erlang.load_nif(String.to_charlist(Path.expand(path)), 0)
  def loaded, do: :erlang.nif_error(:j2_batch_not_loaded)
  def integrate(_, _, _, _, _), do: :erlang.nif_error(:j2_batch_not_loaded)

  def available? do
    loaded()
  rescue
    ErlangError -> false
  end

  def row_bytes, do: @row
  def count(duration, cadence), do: Scenario.last_sample_index(duration, cadence) + 1

  # A day at one-second output still fits in a single call.
  def capacity(duration, cadence),
    do: min(16, div(8 * 1024 * 1024, count(duration, cadence) * @row))

  def pack(state) do
    {x, y, z} = state.position_km
    {u, v, w} = state.velocity_km_s

    <<state.epoch.seconds_since_j2000::float-native, x::float-native, y::float-native,
      z::float-native, u::float-native, v::float-native, w::float-native>>
  end

  def at(rows, index, template) do
    <<t::float-native, x::float-native, y::float-native, z::float-native, u::float-native,
      v::float-native, w::float-native>> = binary_part(rows, index * @row, @row)

    %{
      template
      | epoch: %{template.epoch | seconds_since_j2000: t},
        position_km: {x, y, z},
        velocity_km_s: {u, v, w}
    }
  end

  def run(seeds, body, duration, cadence, step) do
    gravity = Gravity.zonal_j2(body.mu_km3_s2, body.equatorial_radius_km, body.j2)
    integrate(seeds, gravity, duration * 1.0, cadence * 1.0, step * 1.0)
  end
end
