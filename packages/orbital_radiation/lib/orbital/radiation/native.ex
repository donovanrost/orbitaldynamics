defmodule Orbital.Radiation.Native do
  @moduledoc false
  @on_load :load
  def load,
    do: :erlang.load_nif(:filename.join(:code.priv_dir(:orbital_radiation), ~c"radiation"), 0)

  def prepare(_, _, _, _), do: :erlang.nif_error(:not_loaded)
  def integrate(_, _, _, _, _, _), do: :erlang.nif_error(:not_loaded)
  def evaluate(_, _, _, _), do: :erlang.nif_error(:not_loaded)
end
