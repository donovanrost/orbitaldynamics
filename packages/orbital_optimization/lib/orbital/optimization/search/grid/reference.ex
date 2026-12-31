defmodule Orbital.Optimization.Search.Grid.Reference do
  @moduledoc false
  alias Orbital.Optimization.Search.Grid.Candidate

  def generate(base_scenario, burn_epoch_s_values, delta_v_km_s_values, id_prefix) do
    for {burn_epoch_s, epoch_index} <- Enum.with_index(burn_epoch_s_values, 1),
        {delta_v_km_s, delta_v_index} <- Enum.with_index(delta_v_km_s_values, 1) do
      Candidate.scenario(
        base_scenario,
        id_prefix,
        epoch_index,
        delta_v_index,
        burn_epoch_s,
        delta_v_km_s
      )
    end
  end
end
