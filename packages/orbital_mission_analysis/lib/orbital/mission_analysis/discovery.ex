defmodule Orbital.MissionAnalysis.Discovery do
  @moduledoc """
  Conservative surface discovery. Prepare shared context once per fleet.
  A filter takes levels of Earth-fixed blocks and horizon spans, retaining
  every possible opportunity. Return nil for unsupported sessions. Native
  adapters may additionally index, certify interiors and batch search.
  """
  @callback prepare(list(), list(), term(), number() | nil) :: term()
  @callback filter(map(), term()) :: (list(), list() -> list()) | nil
  @callback native() :: module() | nil
  def adapter(model) do
    if Code.ensure_loaded?(model) and function_exported?(model, :discovery, 0),
      do: model.discovery()
  end

  def native(model) do
    if adapter = adapter(model), do: adapter.native()
  end
end
