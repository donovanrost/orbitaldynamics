defmodule Orbital.Lineage.Context do
  @moduledoc """
  The risk-context stage: the values a family's risk rows contribute to a recommendation.

  A declaration is

      %{
        prefix: "link_capacity_pressure_",
        match: %{"feedback_scope" => "link_capacity", ["type", "risk_type"] => "x"},
        fields: [{"ground_station_ids", "ground_station_id"}, {"source_window_ids", [..]}]
      }

  `match` is an `Orbital.Lineage.Match` spec (a map of conditions, or a list of alternatives).
  `context/2` keeps the risks it holds for and collects, per field, the distinct non-`nil` values of the
  risks' key (or, for a list of keys, of the keys, lists flattened) under `prefix <> field`. A field
  source `{:first, spec, keys}` takes, from the matching risks that satisfy `spec`, the first
  truthy value among `keys` (a fallback chain). Fields without values are left out.
  """

  alias Orbital.Lineage.Match

  @type declaration :: %{prefix: String.t(), match: Match.spec(), fields: [{String.t(), term()}]}

  @doc "The context map of `risks` (`%{}` unless `risks` is a list)."
  @spec context(declaration(), term()) :: map()
  def context(declaration, risks) when is_list(risks) do
    matching =
      risks
      |> Enum.map(&stringify_keys/1)
      |> Enum.filter(&Match.holds?(declaration.match, &1))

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

  @doc "The `{key, source}` pairs `context/2` reads, with the prefix applied to the keys."
  @spec field_pairs(declaration()) :: [{String.t(), term()}]
  def field_pairs(declaration),
    do: Enum.map(declaration.fields, fn {field, keys} -> {declaration.prefix <> field, keys} end)

  defp values(risks, {:first, spec, keys}) do
    risks
    |> Enum.filter(&Match.holds?(spec, &1))
    |> Enum.map(fn risk -> Enum.find_value(keys, &Map.get(risk, &1)) end)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
  end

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
