defmodule Orbital.Optimization.Search.Native do
  @moduledoc false
  @on_load :load
  def load do
    :erlang.load_nif(:filename.join(:code.priv_dir(:orbital_optimization), ~c"search"), 0)
  end

  def neighborhood(_axes, _limit), do: :erlang.nif_error(:not_loaded)
  def grid(_epochs, _deltas, _consumed), do: :erlang.nif_error(:not_loaded)
end
