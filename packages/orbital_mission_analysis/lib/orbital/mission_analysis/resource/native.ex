defmodule Orbital.MissionAnalysis.Resource.Native do
  @moduledoc false
  @on_load :load
  def load,
    do:
      :erlang.load_nif(
        :filename.join(:code.priv_dir(:orbital_mission_analysis), ~c"resource_v1"),
        0
      )

  def energy(_, _, _), do: :erlang.nif_error(:not_loaded)
  def circuit(_, _, _, _, _), do: :erlang.nif_error(:not_loaded)
  def paired_energy(_, _, _, _), do: :erlang.nif_error(:not_loaded)
  def paired_circuit(_, _, _, _), do: :erlang.nif_error(:not_loaded)
  def batch(_, _, _, _, _), do: :erlang.nif_error(:not_loaded)
end
