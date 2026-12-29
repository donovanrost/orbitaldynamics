defmodule Orbital.Campaign.Planner.HardFeasibility.Native do
  @moduledoc false
  @on_load :load
  def load do
    :erlang.load_nif(:filename.join(:code.priv_dir(:orbital_campaign), ~c"feasibility"), 0)
  end

  def evaluate(rows) do
    case small(rows) do
      :dirty -> large(rows)
      results -> results
    end
  end

  def small(_rows), do: :erlang.nif_error(:nif_not_loaded)
  def large(_rows), do: :erlang.nif_error(:nif_not_loaded)
end
