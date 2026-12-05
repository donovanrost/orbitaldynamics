defmodule OrbitalDynamics.CampaignPlanner.RowFields do
  @moduledoc """
  Field access and fill-in helpers for planner request maps and report rows.
  """

  @doc """
  The value under `key` in a request map that may be keyed by atoms or strings.

  The atom form is tried first and the string form when the atom value is `nil`. String keys
  never create atoms: a string with no existing atom cannot be a key.
  """
  def get_key(nil, _key), do: nil

  def get_key(%{} = map, key) when is_atom(key),
    do: fetch_key_or_alias(map, key, Atom.to_string(key))

  def get_key(%{} = map, key) when is_binary(key) do
    alias_key =
      try do
        String.to_existing_atom(key)
      rescue
        ArgumentError -> nil
      end

    case Map.fetch(map, key) do
      {:ok, nil} -> alias_key && Map.get(map, alias_key)
      {:ok, value} -> value
      :error -> alias_key && Map.get(map, alias_key)
    end
  end

  @doc "The map without its `nil`, empty-string and empty-list values."
  def reject_empty_values(map) do
    map
    |> Enum.reject(fn {_key, value} -> value in [nil, "", []] end)
    |> Map.new()
  end

  @doc "Sets `field` to `value` unless the map has a value for it or `value` is empty."
  def put_default_if_present(map, _field, value) when value in [nil, "", [], %{}], do: map

  def put_default_if_present(map, field, value) do
    case Map.get(map, field) do
      existing when existing in [nil, ""] -> Map.put(map, field, value)
      _existing -> map
    end
  end

  defp fetch_key_or_alias(map, key, alias_key) do
    case Map.fetch(map, key) do
      {:ok, nil} -> Map.get(map, alias_key)
      {:ok, value} -> value
      :error -> Map.get(map, alias_key)
    end
  end
end
