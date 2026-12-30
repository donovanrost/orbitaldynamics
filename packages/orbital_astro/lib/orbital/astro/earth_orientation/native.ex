defmodule Orbital.Astro.EarthOrientation.Native do
  @moduledoc false
  @on_load :load
  def load do
    :erlang.load_nif(:filename.join(:code.priv_dir(:orbital_astro), ~c"earth_orientation_v1"), 0)
  end

  def prepare_state(_, _, _, _, _), do: :erlang.nif_error(:not_loaded)
  def small_states(_, _, _, _, _), do: :erlang.nif_error(:not_loaded)
  def batch_states(_, _, _, _, _), do: :erlang.nif_error(:not_loaded)
  def tt_bounds(_, _), do: :erlang.nif_error(:not_loaded)
  def scale(:utc), do: 0
  def scale(:tai), do: 1
  def scale(:tt), do: 2
  def scale(:tdb), do: 3
  def scale(_), do: nil

  def small(_, _, _, _), do: :erlang.nif_error(:not_loaded)
  def batch(_, _, _, _), do: :erlang.nif_error(:not_loaded)
  def polar(_), do: :erlang.nif_error(:not_loaded)
  def celestial(_), do: :erlang.nif_error(:not_loaded)
  def compose(_, _, _, _), do: :erlang.nif_error(:not_loaded)
  def locator(_, _, _, _, _), do: :erlang.nif_error(:not_loaded)
  def nutation(_, _, _, _, _, _), do: :erlang.nif_error(:not_loaded)
end
