defmodule Orbital.Astro.EarthOrientation.Native do
  @moduledoc false
  @on_load :load
  def load do
    :erlang.load_nif(:filename.join(:code.priv_dir(:orbital_astro), ~c"earth_orientation_v1"), 0)
  end

  def small(_, _, _, _), do: :erlang.nif_error(:not_loaded)
  def batch(_, _, _, _), do: :erlang.nif_error(:not_loaded)
  def polar(_), do: :erlang.nif_error(:not_loaded)
  def celestial(_), do: :erlang.nif_error(:not_loaded)
  def compose(_, _, _, _), do: :erlang.nif_error(:not_loaded)
  def locator(_, _, _, _, _), do: :erlang.nif_error(:not_loaded)
  def nutation(_, _, _, _, _, _), do: :erlang.nif_error(:not_loaded)
end
