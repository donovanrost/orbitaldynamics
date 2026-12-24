defmodule Orbital.MissionAnalysis.Resource.Strategy do
  @moduledoc false
  alias Orbital.MissionAnalysis.Resource.{
    Battery,
    DataStorage,
    Model,
    NativeBattery,
    ReactionWheels,
    Thermal
  }

  # Resolve each session separately. A certified trajectory may also justify
  # skipping stationary recorder inputs, but never supplies another battery's state.
  def prepare(models, asset, policy, state_at, cache, idle?) do
    contexts =
      Enum.map(models, fn model ->
        unless idle?, do: NativeBattery.prepare(asset, model, policy, state_at, cache)
      end)

    source = Enum.find(contexts, & &1)

    models =
      Enum.zip_with(models, contexts, fn model, battery ->
        steady =
          policy.resources.compact_replay and model.module == DataStorage and
            model.session.contacts == {}

        strategy = %{
          name: name(model.module),
          battery: battery,
          steady: steady,
          source: source,
          kinematics: model.module == ReactionWheels,
          reusable:
            model.boundary_status == :complete and cache[:resource_mesh] != nil and
              Model.reusable?(model)
        }

        Map.put(model, :strategy, strategy)
      end)

    {models, source != nil}
  end

  defp name(Battery), do: "battery"
  defp name(ReactionWheels), do: "wheels"
  defp name(DataStorage), do: "recorder"
  defp name(Thermal), do: "thermal"
  defp name(_), do: "other"

  def advance(%{battery: ctx}, grid, segment, pair, scalar) when not is_nil(ctx),
    do: NativeBattery.advance(ctx, grid, segment, pair, scalar)

  def advance(%{steady: true, source: source}, _, segment, {acc, cache}, scalar) do
    stationary = segment.phase == "hold" and NativeBattery.stationary?(source, segment)
    scalar.(0, {%{acc | stationary: stationary, steady: nil}, cache})
  end

  def advance(_, _, _, pair, scalar), do: scalar.(0, pair)
end
