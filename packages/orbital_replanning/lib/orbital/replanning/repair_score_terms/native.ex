defmodule Orbital.Replanning.RepairScoreTerms.Native do
  @moduledoc false
  @on_load :load
  def load do
    :erlang.load_nif(:filename.join(:code.priv_dir(:orbital_replanning), ~c"repair"), 0)
  end

  def small(_row), do: :erlang.nif_error(:nif_not_loaded)
  def large(_row), do: :erlang.nif_error(:nif_not_loaded)
  def pressure_keys, do: :erlang.nif_error(:nif_not_loaded)
end
