defmodule Orbital.ManeuverDesign.Native do
  @moduledoc false
  @on_load :load
  def load,
    do:
      :erlang.load_nif(
        :filename.join(:code.priv_dir(:orbital_maneuver_design), ~c"maneuver_design"),
        0
      )

  def budget(_, _, _, _), do: :erlang.nif_error(:not_loaded)
  def start_small(_, _), do: :erlang.nif_error(:not_loaded)
  def supply_small(_, _, _), do: :erlang.nif_error(:not_loaded)
  def start(_, _), do: :erlang.nif_error(:not_loaded)
  def supply(_, _, _), do: :erlang.nif_error(:not_loaded)
end
