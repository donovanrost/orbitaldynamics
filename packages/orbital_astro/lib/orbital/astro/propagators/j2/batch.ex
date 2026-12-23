defmodule Orbital.Astro.Propagators.J2.Batch do
  @moduledoc false
  alias Orbital.Astro.Propagators.Numerical.Gravity
  alias Orbital.Astro.Trajectory.Rows

  @nifs [loaded: 0, integrate: 5]
  def load(path), do: :erlang.load_nif(String.to_charlist(Path.expand(path)), 0)
  def loaded, do: :erlang.nif_error(:j2_batch_not_loaded)
  def integrate(_, _, _, _, _), do: :erlang.nif_error(:j2_batch_not_loaded)

  def available? do
    loaded()
  rescue
    ErlangError -> false
  end

  # A day at one-second output still fits in a single call.
  def capacity(duration, cadence),
    do: min(16, div(8 * 1024 * 1024, Rows.count(duration, cadence) * Rows.row_bytes()))

  def run(seeds, body, duration, cadence, step) do
    gravity = Gravity.zonal_j2(body.mu_km3_s2, body.equatorial_radius_km, body.j2)
    integrate(seeds, gravity, duration * 1.0, cadence * 1.0, step * 1.0)
  end
end
