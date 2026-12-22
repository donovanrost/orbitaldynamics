defmodule Orbital.MissionAnalysis.Asset do
  @moduledoc """
  An asset with a sampled trajectory, declared model capabilities, and budgets.

  Capability keys are trusted Elixir model modules; their values are payload
  configurations interpreted by that model. Resource names carry their units
  (for example `energy_wh`); budgets are non-replenishing planning assumptions.
  """
  alias Orbital.Foundation.{Arguments, Frame, StateVector}
  alias Orbital.Foundation.Trajectory

  @enforce_keys [:id, :trajectory, :capabilities, :resource_budgets]
  defstruct @enforce_keys

  @type t :: %__MODULE__{
          id: String.t(),
          trajectory: Trajectory.t(),
          capabilities: map(),
          resource_budgets: map()
        }

  def new!(id, %Trajectory{} = trajectory, capabilities, resource_budgets)
      when is_map(capabilities) do
    unless Enum.all?(capabilities, fn {module, config} -> is_atom(module) and is_map(config) end),
      do: raise(ArgumentError, "capabilities must map model modules to configurations")

    %__MODULE__{
      id: Arguments.id!(id),
      trajectory: trajectory,
      capabilities: capabilities,
      resource_budgets: Arguments.budgets!(resource_budgets)
    }
  end

  @doc false
  def validate_trajectory!(asset, scale) do
    new!(asset.id, asset.trajectory, asset.capabilities, asset.resource_budgets)
    states = asset.trajectory.states

    unless is_list(states) and length(states) in 2..10_000,
      do: raise(ArgumentError, "trajectories require 2..10000 ordered samples")

    first = hd(states)

    Enum.reduce(states, nil, fn %StateVector{} = state, previous ->
      Arguments.vector!(state.position_km, "position_km")
      Arguments.vector!(state.velocity_km_s, "velocity_km_s")

      t =
        Arguments.number!(
          Orbital.Foundation.Epoch.to_seconds(state.epoch),
          "sample epoch",
          -1.0e12,
          1.0e12
        )

      unless state.epoch.scale ==
               scale and
               Frame.compatible?(first.frame, state.frame),
             do:
               raise(
                 ArgumentError,
                 "trajectory frames/time scales must be consistent; no implicit conversion"
               )

      if previous != nil and t <= previous,
        do: raise(ArgumentError, "sample epochs must strictly increase")

      t
    end)

    asset
  end
end
