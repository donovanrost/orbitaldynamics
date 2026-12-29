defmodule Orbital.Attitude.Native do
  @moduledoc false
  @on_load :load
  def load,
    do: :erlang.load_nif(:filename.join(:code.priv_dir(:orbital_attitude), ~c"dynamics"), 0)

  def slew_direct(_, _, _, _, _), do: :erlang.nif_error(:not_loaded)
  def slew_check(_, _, _), do: :erlang.nif_error(:not_loaded)
  def slew_search(_, _, _, _, _, _, _), do: :erlang.nif_error(:not_loaded)
  def envelope_single(_, _, _, _), do: :erlang.nif_error(:not_loaded)
  def envelope_limits(_, _, _, _), do: :erlang.nif_error(:not_loaded)
  def agility_limits(_, _, _, _, _), do: :erlang.nif_error(:not_loaded)
  def pointing(_, _, _), do: :erlang.nif_error(:not_loaded)
  def pointing_many(_, _), do: :erlang.nif_error(:not_loaded)
  def bisector(_, _, _), do: :erlang.nif_error(:not_loaded)
  def integrate(_, _, _, _, _, _), do: :erlang.nif_error(:not_loaded)
end
