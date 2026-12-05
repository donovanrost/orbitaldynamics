defmodule Orbital.Lineage.Context do
  @moduledoc """
  The risk-context stage: the values a family's risk rows contribute to a recommendation.

  A declaration is

      %{
        prefix: "link_capacity_pressure_",
        match: %{"feedback_scope" => "link_capacity", ["type", "risk_type"] => "x"},
        fields: [{"ground_station_ids", "ground_station_id"}, {"source_window_ids", [..]}]
      }

  `context/2` keeps the risks matching every `match` entry (a list of keys matches when any of
  them holds the value) and collects, per field, the distinct non-`nil` values of the risks'
  key (or, for a list of keys, of the keys, lists flattened) under `prefix <> field`. Fields
  without values are left out.
  """

  @type declaration :: %{prefix: String.t(), match: map(), fields: [{String.t(), term()}]}

  @doc "The context map of `risks` (`%{}` unless `risks` is a list)."
  @spec context(declaration(), term()) :: map()
  def context(declaration, risks) when is_list(risks) do
    matching =
      risks
      |> Enum.map(&stringify_keys/1)
      |> Enum.filter(&matches?(&1, declaration.match))

    declaration.fields
    |> Map.new(fn {field, keys} -> {declaration.prefix <> field, values(matching, keys)} end)
    |> Enum.reject(fn {_key, values} -> values == [] end)
    |> Map.new()
  end

  def context(_declaration, _risks), do: %{}

  @doc "The keys `context/2` can produce."
  @spec context_keys(declaration()) :: [String.t()]
  def context_keys(declaration),
    do: Enum.map(declaration.fields, &(declaration.prefix <> elem(&1, 0)))

  defp matches?(%{} = risk, match) do
    Enum.all?(match, fn
      {keys, value} when is_list(keys) -> Enum.any?(keys, &(risk[&1] == value))
      {key, value} -> risk[key] == value
    end)
  end

  defp matches?(_risk, _match), do: false

  defp values(risks, keys) when is_list(keys) do
    risks
    |> Enum.flat_map(fn risk -> Enum.flat_map(keys, &List.wrap(Map.get(risk, &1))) end)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
  end

  defp values(risks, key) do
    risks |> Enum.map(&Map.get(&1, key)) |> Enum.reject(&is_nil/1) |> Enum.uniq()
  end

  defp stringify_keys(%{} = map) do
    Map.new(map, fn
      {key, value} when is_atom(key) -> {Atom.to_string(key), value}
      {key, value} -> {key, value}
    end)
  end

  defp stringify_keys(value), do: value
end
