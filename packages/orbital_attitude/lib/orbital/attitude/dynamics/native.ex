defmodule Orbital.Attitude.Dynamics.Native do
  @moduledoc false
  @on_load :load
  def load,
    do: :erlang.load_nif(:filename.join(:code.priv_dir(:orbital_attitude), ~c"dynamics"), 0)

  def integrate(_, _, _, _, _, _), do: :erlang.nif_error(:not_loaded)
end
