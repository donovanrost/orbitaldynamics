defmodule Orbital.Campaign.FeasibilityReference do
  @moduledoc false

  # Frozen arithmetic on reduced inputs, independent of the native adapter.
  def evaluate(
        {{initial, rows, final, minimum}, {bits?, value, required, completion?, threshold}}
      ) do
    soc = Enum.min([initial] ++ Enum.flat_map(rows, &Tuple.to_list/1) ++ [final])
    supported = if bits?, do: value / 8_000_000, else: value

    actual =
      if completion?, do: min(supported / required, 1.0), else: max(required - supported, 0.0)

    passed = if completion?, do: actual >= threshold, else: actual <= threshold
    {{soc, soc >= minimum}, {supported, actual, passed}}
  end
end
