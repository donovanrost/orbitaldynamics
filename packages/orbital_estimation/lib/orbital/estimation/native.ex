defmodule Orbital.Estimation.Native do
  @moduledoc false
  @on_load :load
  def load,
    do: :erlang.load_nif(:filename.join(:code.priv_dir(:orbital_estimation), ~c"estimation"), 0)

  def filter_update(_input), do: :erlang.nif_error(:not_loaded)
  def filter_replay(_inputs), do: :erlang.nif_error(:not_loaded)
end
