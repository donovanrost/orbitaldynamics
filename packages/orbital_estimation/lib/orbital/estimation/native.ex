defmodule Orbital.Estimation.Native do
  @moduledoc false
  @on_load :load
  def load,
    do: :erlang.load_nif(:filename.join(:code.priv_dir(:orbital_estimation), ~c"estimation"), 0)

  def gnss_small(_input), do: :erlang.nif_error(:not_loaded)
  def gnss_batch(_inputs), do: :erlang.nif_error(:not_loaded)
  def station_observation(_input), do: :erlang.nif_error(:not_loaded)
  def fit_problem(_input), do: :erlang.nif_error(:not_loaded)
  def fit_chunk(_start, _rows, _finish), do: :erlang.nif_error(:not_loaded)
  def filter_update(_input), do: :erlang.nif_error(:not_loaded)
  def filter_replay(_inputs), do: :erlang.nif_error(:not_loaded)
end
