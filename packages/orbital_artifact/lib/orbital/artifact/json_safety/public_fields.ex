defmodule Orbital.Artifact.JsonSafety.PublicFields do
  @moduledoc """
  Reads fields from untrusted maps that may use string or atom keys.

  A lookup never creates atoms. When a map carries both the string and the atom
  form of the same key the lookup reports an alias collision instead of picking
  one. Maps larger than `max_entries` are only probed for the requested key
  rather than scanned.
  """

  @type result :: :missing | {:ok, term()} | {:alias_collision, String.t()}

  @doc "Fetches `key` (a string) from `map`, honouring atom aliases."
  @spec fetch(term(), String.t(), pos_integer()) :: result()
  def fetch(%{} = map, key, max_entries) when is_binary(key) do
    matches =
      if map_size(map) > max_entries do
        probe(map, key)
      else
        Enum.filter(map, fn {map_key, _value} -> key_matches?(map_key, key) end)
      end

    case matches do
      [] -> :missing
      [{_key, value}] -> {:ok, value}
      _matches -> {:alias_collision, key}
    end
  end

  def fetch(_map, _key, _max_entries), do: :missing

  @doc "Value of `key`, or `default` when absent or ambiguous."
  def get(map, key, max_entries, default \\ nil) do
    case fetch(map, key, max_entries) do
      {:ok, value} -> value
      _result -> default
    end
  end

  @doc "True when `key` is present exactly once."
  def present?(map, key, max_entries), do: match?({:ok, _}, fetch(map, key, max_entries))

  defp probe(map, key) do
    string = if Map.has_key?(map, key), do: [{key, Map.fetch!(map, key)}], else: []

    atom =
      case existing_atom(key) do
        nil ->
          []

        atom_key ->
          if Map.has_key?(map, atom_key), do: [{atom_key, Map.fetch!(map, atom_key)}], else: []
      end

    string ++ atom
  end

  defp existing_atom(key) do
    String.to_existing_atom(key)
  rescue
    ArgumentError -> nil
  end

  defp key_matches?(map_key, target) when is_binary(map_key), do: map_key == target
  defp key_matches?(map_key, target) when is_atom(map_key), do: Atom.to_string(map_key) == target
  defp key_matches?(_map_key, _target), do: false
end
