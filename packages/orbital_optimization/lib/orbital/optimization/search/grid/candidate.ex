defmodule Orbital.Optimization.Search.Grid.Candidate do
  @moduledoc false
  alias Orbital.Foundation.{Epoch, Maneuver.ImpulsiveBurn}
  alias Orbital.Astro.Scenario

  def scenario(
        %Scenario{} = base_scenario,
        id_prefix,
        epoch_index,
        delta_v_index,
        burn_epoch_s,
        delta_v_km_s
      ) do
    scenario_id = "#{id_prefix}_#{epoch_index}_#{delta_v_index}"
    burn_epoch = Epoch.add(base_scenario.initial_state.epoch, burn_epoch_s)

    burn =
      ImpulsiveBurn.new!(
        "#{scenario_id}_burn",
        burn_epoch,
        delta_v_km_s,
        base_scenario.initial_state.frame
      )

    %Scenario{
      base_scenario
      | id: scenario_id,
        maneuvers: base_scenario.maneuvers ++ [burn]
    }
  end
end
