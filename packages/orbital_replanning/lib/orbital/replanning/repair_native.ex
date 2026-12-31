defmodule Orbital.Replanning.RepairNative do
  @moduledoc false
  @on_load :load
  def load do
    :erlang.load_nif(:filename.join(:code.priv_dir(:orbital_replanning), ~c"repair"), 0)
  end

  def rank_small(_batch), do: :erlang.nif_error(:nif_not_loaded)
  def rank_large(_batch), do: :erlang.nif_error(:nif_not_loaded)
  def small(_row), do: :erlang.nif_error(:nif_not_loaded)
  def large(_row), do: :erlang.nif_error(:nif_not_loaded)
  def pressure_keys, do: :erlang.nif_error(:nif_not_loaded)
end
