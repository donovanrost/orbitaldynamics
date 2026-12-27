defmodule Orbital.Events.Crosslink.Native do
  @moduledoc false
  @on_load :load
  def load,
    do: :erlang.load_nif(:filename.join(:code.priv_dir(:orbital_events), ~c"crosslink"), 0)

  def station(_, _, _, _), do: :erlang.nif_error(:not_loaded)
  def bounds(_, _, _), do: :erlang.nif_error(:not_loaded)
  def candidates(_, _, _, _), do: :erlang.nif_error(:not_loaded)
  def intervals(_, _, _, _, _, _), do: :erlang.nif_error(:not_loaded)
  def gather(_, _, _, _, _, _), do: :erlang.nif_error(:not_loaded)
  def sample(_, _, _, _), do: :erlang.nif_error(:not_loaded)
  def scan(_, _, _, _, _, _), do: :erlang.nif_error(:not_loaded)
end
