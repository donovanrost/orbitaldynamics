defmodule Orbital.Campaign.Planner.StrategicScoreTerms.Native do
  @moduledoc false
  @on_load :load
  def load do
    :erlang.load_nif(:filename.join(:code.priv_dir(:orbital_campaign), ~c"strategy"), 0)
  end

  def small(_rows), do: :erlang.nif_error(:nif_not_loaded)
  def large(_rows), do: :erlang.nif_error(:nif_not_loaded)
  def term_names, do: :erlang.nif_error(:nif_not_loaded)
end
