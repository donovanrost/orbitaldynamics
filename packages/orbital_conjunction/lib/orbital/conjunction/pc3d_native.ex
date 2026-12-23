defmodule Orbital.Conjunction.Pc3DNative do
  @moduledoc false
  @on_load :load
  def load,
    do: :erlang.load_nif(:filename.join(:code.priv_dir(:orbital_conjunction), ~c"pc3d"), 0)

  def usage(_, _, _), do: :erlang.nif_error(:not_loaded)
  def calculate(_, _, _, _, _, _, _), do: :erlang.nif_error(:not_loaded)
end
