defmodule Orbital.MissionAnalysis.Resource.Strategy do
  @moduledoc false
  alias Orbital.MissionAnalysis.Resource.{
    Battery,
    DataStorage,
    Model,
    NativeBattery,
    NativeGrid,
    NativeThermal,
    ThermalNetwork,
    NativeWheels,
    ReactionWheels,
    Thermal
  }

  # Resolve each session separately. A certified trajectory may also justify
  # skipping stationary recorder inputs, but never supplies another battery's state.
  def prepare(models, asset, policy, state_at, cache, idle?) do
    contexts =
      Enum.map(models, fn model ->
        if not idle? or is_map_key(model.initial, "arrays") or
             is_map_key(model.initial, "shadowed_s"),
           do: NativeBattery.prepare(asset, model, policy, state_at, cache)
      end)

    frame =
      Enum.find_value(contexts, fn ctx -> ctx && ctx.session.generation_session.scene.frame end)

    models =
      Enum.zip_with(models, contexts, fn model, battery ->
        steady =
          policy.resources.compact_replay and model.module == DataStorage and
            model.session.contacts == {}

        strategy = %{
          name: name(model.module),
          battery: battery,
          steady: steady,
          frame: frame,
          wheels:
            if(model.module == ReactionWheels and not is_nil(frame),
              do: NativeWheels.prepare(model.session)
            ),
          kinematics: model.module == ReactionWheels,
          reusable:
            model.boundary_status == :complete and cache[:resource_mesh] != nil and
              Model.reusable?(model)
        }

        strategy =
          if model.module == ThermalNetwork do
            Map.put(
              strategy,
              :network,
              NativeThermal.prepare(model, asset, policy, state_at, cache)
            )
          else
            strategy
          end

        Map.put(model, :strategy, strategy)
      end)

    {models, frame != nil or Enum.any?(models, &is_map(&1.strategy[:network]))}
  end

  defp name(Battery), do: "battery"
  defp name(ReactionWheels), do: "wheels"
  defp name(DataStorage), do: "recorder"
  defp name(Orbital.MissionAnalysis.Resource.ThermalNetwork), do: "thermal_network"
  defp name(Thermal), do: "thermal"
  defp name(_), do: "other"

  def advance(%{battery: ctx}, grid, segment, pair, scalar) when not is_nil(ctx),
    do: NativeBattery.advance(ctx, grid, segment, pair, scalar)

  def advance(%{network: ctx}, grid, segment, pair, scalar) when is_map(ctx),
    do: NativeThermal.advance(ctx, grid, segment, pair, scalar)

  def advance(%{wheels: ctx, frame: frame}, grid, %{phase: "hold"} = segment, pair, scalar)
      when not is_nil(ctx),
      do: NativeWheels.advance(ctx, frame, grid, segment, pair, scalar)

  def advance(%{steady: true, frame: frame}, _, segment, {acc, cache}, scalar) do
    stationary = segment.phase == "hold" and match?({:fixed, _}, NativeGrid.pose(segment, frame))
    scalar.(0, {%{acc | stationary: stationary, steady: nil}, cache})
  end

  def advance(_, _, _, pair, scalar), do: scalar.(0, pair)
end
