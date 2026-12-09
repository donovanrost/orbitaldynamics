defmodule Orbital.Sgp4.Native do
  @moduledoc false
  @on_load :load
  def load,
    do: :erlang.load_nif(:filename.join(:code.priv_dir(:orbital_sgp4), ~c"sgp4_native"), 0)

  def init(_, _, _, _), do: :erlang.nif_error(:not_loaded)
  def propagate(_, _), do: :erlang.nif_error(:not_loaded)
  def batch(_, _, _), do: :erlang.nif_error(:not_loaded)
  def build(), do: :erlang.nif_error(:not_loaded)
end
