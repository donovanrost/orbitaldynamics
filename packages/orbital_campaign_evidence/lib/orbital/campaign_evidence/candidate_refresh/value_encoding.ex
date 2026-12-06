defmodule Orbital.CampaignEvidence.CandidateRefresh.ValueEncoding do
  @moduledoc """
  The two encodings of source-report rows that `Orbital.Artifact.Encoding` does not provide.

  Everything else the old private copy offered (`stable_id_or_nil`, `stringify_keys`,
  `encode_value`, `numeric_value`, `compact_nil_values`) is now `Orbital.Artifact.Encoding`.

    * `normalized_token/1`: lowercase, whitespace and dash separated words joined by `_`.
    * `encode_value_preserving_lists/1`: like `Encoding.encode_value/1` but keyword lists stay lists
      (candidate-refresh rows treat `[a: 1]` as a list of pairs, not as a map) and `:null` stays
      the string `"null"`.
  """

  alias Orbital.Artifact.Encoding

  @doc "Normalises a value to a lowercase underscore token; `nil` stays `nil`."
  def normalized_token(value) do
    case Encoding.encode_value(value) do
      nil ->
        nil

      value ->
        value
        |> String.trim()
        |> String.downcase()
        |> String.replace(~r/[\s-]+/, "_")
        |> String.trim("_")
    end
  end

  @doc "Encodes atoms and tuples; maps and lists are mapped element-wise, keyword lists stay lists."
  def encode_value_preserving_lists(%{} = map) do
    Map.new(map, fn {key, value} ->
      {encode_value_preserving_lists(key), encode_value_preserving_lists(value)}
    end)
  end

  def encode_value_preserving_lists(values) when is_list(values) do
    Enum.map(values, &encode_value_preserving_lists/1)
  end

  def encode_value_preserving_lists(value) when is_tuple(value),
    do: value |> Tuple.to_list() |> encode_value_preserving_lists()

  def encode_value_preserving_lists(nil), do: nil
  def encode_value_preserving_lists(value) when is_boolean(value), do: value
  def encode_value_preserving_lists(value) when is_atom(value), do: Atom.to_string(value)
  def encode_value_preserving_lists(value), do: value
end
