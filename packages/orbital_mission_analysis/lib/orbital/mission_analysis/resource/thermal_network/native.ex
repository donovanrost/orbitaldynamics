defmodule Orbital.MissionAnalysis.Resource.ThermalNetwork.Native do
  @moduledoc false
  @on_load :load
  def load,
    do:
      :erlang.load_nif(
        :filename.join(:code.priv_dir(:orbital_mission_analysis), ~c"thermal_v1"),
        0
      )

  def batch(_, _, _, _, _), do: :erlang.nif_error(:not_loaded)
end
