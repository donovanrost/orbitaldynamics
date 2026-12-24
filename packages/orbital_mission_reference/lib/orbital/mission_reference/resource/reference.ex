defmodule Orbital.MissionReference.Resource.Reference do
  @moduledoc false
  alias Orbital.MissionAnalysis.Resource.{Policy, Battery}
  alias Orbital.MissionAnalysis.Support, as: S

  def policy!(c, compact \\ false) do
    S.fields!(
      c,
      ~w(assets sample_steps_s max_intervals_per_asset max_evaluations),
      "resource policy"
    )

    assets =
      Map.new(c["assets"], fn {id, models} ->
        {id,
         Enum.map(models, fn m ->
           S.fields!(m, ~w(id model configuration), "reference resource model")

           {module, keys} =
             case m["model"] do
               "battery" ->
                 {Battery, ["energy_wh"]}

               "data_storage" ->
                 {Orbital.MissionAnalysis.Resource.DataStorage, ["stored_bit"]}

               "thermal_network" ->
                 {Orbital.MissionAnalysis.Resource.ThermalNetwork, ["temperature_k"]}

               "thermal" ->
                 {Orbital.MissionAnalysis.Resource.Thermal, ["temperature_k"]}

               "reaction_wheels" ->
                 {Orbital.MissionAnalysis.Resource.ReactionWheels,
                  [
                    "wheel_momentum_nms"
                    | Orbital.MissionAnalysis.Resource.ReactionWheels.keys(
                        length(m["configuration"]["wheel_axes_body"])
                      )
                  ]}

               _ ->
                 raise ArgumentError, "unsupported reference resource model"
             end

           %{
             id: m["id"],
             module: module,
             configuration: m["configuration"],
             exclusive_cost_keys: keys
           }
         end)}
      end)

    Policy.new!(assets,
      compact_replay: compact,
      sample_steps_s: c["sample_steps_s"],
      max_intervals_per_asset: c["max_intervals_per_asset"],
      max_evaluations: c["max_evaluations"]
    )
  end
end
