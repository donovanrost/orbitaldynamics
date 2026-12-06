defmodule Orbital.Campaign.CandidateRefresh.ExecutionPolicy.JsonTerms do
  @moduledoc """
  Bounded, lossless JSON-shaped term normalisation and canonical encoding for policy inputs.
  """

  alias Orbital.Campaign.CandidateRefresh.ExecutionPolicy.Spec

  @max_binary_bytes Spec.max_binary_bytes()
  @max_collection_size Spec.max_collection_size()
  @max_key_bytes Spec.max_key_bytes()
  @max_normalization_depth Spec.max_normalization_depth()
  @max_total_byte_work Spec.max_total_byte_work()
  @max_visited_terms Spec.max_visited_terms()

  @doc false
  def canonical_term(%{} = map) do
    {:map,
     map
     |> Enum.map(fn {key, value} -> {key, canonical_term(value)} end)
     |> Enum.sort_by(&elem(&1, 0))}
  end

  def canonical_term(values) when is_list(values),
    do: {:list, Enum.map(values, &canonical_term/1)}

  def canonical_term(value), do: {:value, value}

  # Keys excluded from the policy fingerprint. The fingerprint identifies declared policy data and
  # versions only. `executable_beam_digests` captures compiled code identity for drift detection
  # (`ExecutionPolicy.verify_executable_modules/1`); hashing it here made policy and refresh
  # identity change whenever an allowlisted module was edited (BUG-INT-7).
  @fingerprint_excluded_keys ["policy_fingerprint", "executable_beam_digests"]

  @doc false
  def fingerprint_normalized(document) do
    document
    |> Map.drop(@fingerprint_excluded_keys)
    |> canonical_term()
    |> :erlang.term_to_binary()
    |> then(&:crypto.hash(:sha256, &1))
    |> Base.encode16(case: :lower)
  end

  @doc false
  def normalize_public_value(value, path), do: normalize_root(value, path, :public)

  @doc false
  def normalize_internal_value(value, path), do: normalize_root(value, path, :internal)

  @doc false
  def normalize_serialized_value(value, path), do: normalize_root(value, path, :serialized)

  @doc false
  def normalize_root(value, path, mode) do
    budget = %{visited_terms: 0, total_byte_work: 0}

    case normalize_value(value, path, mode, 0, budget) do
      {:ok, normalized, _budget} -> {:ok, normalized}
      {:error, reason} -> {:error, reason}
    end
  end

  defp normalize_value(_value, path, _mode, depth, _budget)
       when depth > @max_normalization_depth,
       do: normalization_limit(path, :max_depth, @max_normalization_depth)

  defp normalize_value(value, path, mode, depth, budget) do
    with {:ok, budget} <- visit_term(path, budget) do
      cond do
        is_struct(value) ->
          unsupported_value(mode, path, :struct)

        is_map(value) ->
          normalize_map(value, path, mode, depth, budget)

        list_shaped?(value) ->
          normalize_list(value, path, mode, depth, budget, 0, [])

        is_boolean(value) ->
          {:ok, value, budget}

        value == :null ->
          {:ok, value, budget}

        is_nil(value) and mode in [:public, :internal] ->
          {:ok, :null, budget}

        is_nil(value) and mode == :artifact ->
          {:ok, nil, budget}

        is_nil(value) ->
          {:error, {:noncanonical_null, path}}

        is_binary(value) and byte_size(value) > @max_binary_bytes ->
          normalization_limit(path, :max_binary_bytes, @max_binary_bytes)

        is_binary(value) and not String.valid?(value) ->
          {:error, {:invalid_utf8_string, path}}

        is_binary(value) ->
          with {:ok, budget} <- consume_byte_work(path, budget, byte_size(value)) do
            {:ok, value, budget}
          end

        is_number(value) and finite_number?(value) ->
          {:ok, value, budget}

        is_number(value) ->
          {:error, {:non_finite_number, path}}

        is_tuple(value) ->
          unsupported_value(mode, path, :tuple)

        is_bitstring(value) ->
          unsupported_value(mode, path, :bitstring)

        is_atom(value) and mode == :internal ->
          normalized = Atom.to_string(value)

          with {:ok, budget} <- consume_byte_work(path, budget, byte_size(normalized)) do
            {:ok, normalized, budget}
          end

        is_atom(value) ->
          unsupported_value(mode, path, :atom)

        is_pid(value) ->
          unsupported_value(mode, path, :pid)

        is_reference(value) ->
          unsupported_value(mode, path, :reference)

        is_function(value) ->
          unsupported_value(mode, path, :function)

        true ->
          unsupported_value(mode, path, :port_or_unknown)
      end
    end
  end

  defp normalize_map(map, path, _mode, _depth, _budget)
       when map_size(map) > @max_collection_size,
       do: normalization_limit(path, :max_map_size, @max_collection_size)

  defp normalize_map(map, path, mode, depth, budget) do
    map
    |> Enum.sort_by(fn {key, _value} -> encoded_public_key(key) end)
    |> Enum.reduce_while({:ok, %{}, MapSet.new(), budget}, fn
      {key, value}, {:ok, acc, seen, current_budget} ->
        with {:ok, current_budget} <- visit_term(path, current_budget),
             {:ok, normalized_key} <- normalize_public_key(key, path),
             {:ok, current_budget} <-
               consume_byte_work(path, current_budget, byte_size(normalized_key)),
             false <- MapSet.member?(seen, normalized_key),
             {:ok, normalized_value, current_budget} <-
               normalize_value(
                 value,
                 path <> "." <> normalized_key,
                 mode,
                 depth + 1,
                 current_budget
               ) do
          {:cont,
           {:ok, Map.put(acc, normalized_key, normalized_value), MapSet.put(seen, normalized_key),
            current_budget}}
        else
          true ->
            {:halt, {:error, {:duplicate_normalized_key, path, encoded_public_key(key)}}}

          {:error, reason} ->
            {:halt, {:error, reason}}
        end
    end)
    |> case do
      {:ok, normalized, _seen, current_budget} -> {:ok, normalized, current_budget}
      {:error, reason} -> {:error, reason}
    end
  end

  defp normalize_list([], _path, _mode, _depth, budget, _index, acc),
    do: {:ok, Enum.reverse(acc), budget}

  defp normalize_list([_head | _tail], path, _mode, _depth, _budget, index, _acc)
       when index >= @max_collection_size,
       do: normalization_limit(path, :max_list_size, @max_collection_size)

  defp normalize_list([head | tail], path, mode, depth, budget, index, acc) do
    case normalize_value(head, "#{path}[#{index}]", mode, depth + 1, budget) do
      {:ok, normalized, current_budget} ->
        normalize_list(
          tail,
          path,
          mode,
          depth,
          current_budget,
          index + 1,
          [normalized | acc]
        )

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp normalize_list(_improper, path, mode, _depth, _budget, _index, _acc),
    do: unsupported_value(mode, path, :improper_list)

  defp visit_term(path, %{visited_terms: visited}) when visited >= @max_visited_terms,
    do: normalization_limit(path, :max_visited_terms, @max_visited_terms)

  defp visit_term(_path, budget),
    do: {:ok, Map.update!(budget, :visited_terms, &(&1 + 1))}

  defp consume_byte_work(path, %{total_byte_work: total}, bytes)
       when total + bytes > @max_total_byte_work,
       do: normalization_limit(path, :max_total_byte_work, @max_total_byte_work)

  defp consume_byte_work(_path, budget, bytes),
    do: {:ok, Map.update!(budget, :total_byte_work, &(&1 + bytes))}

  defp normalization_limit(path, limit, maximum),
    do: {:error, {:normalization_limit_exceeded, path, limit, maximum}}

  defp unsupported_value(:public, path, type),
    do: {:error, {:unsupported_json_value, path, type}}

  defp unsupported_value(:internal, path, type),
    do: {:error, {:unsupported_internal_value, path, type}}

  defp unsupported_value(:artifact, path, type),
    do: {:error, {:unsupported_json_value, path, type}}

  defp unsupported_value(:serialized, path, type),
    do: {:error, {:unsupported_json_value, path, type}}

  defp normalize_public_key(key, path) when is_atom(key) do
    key
    |> Atom.to_string()
    |> normalize_public_key(path)
  end

  defp normalize_public_key(key, path) when is_binary(key) do
    cond do
      byte_size(key) > @max_key_bytes ->
        normalization_limit(path, :max_key_bytes, @max_key_bytes)

      not String.valid?(key) ->
        {:error, {:invalid_utf8_key, path}}

      true ->
        {:ok, key}
    end
  end

  defp normalize_public_key(_key, path),
    do: {:error, {:unsupported_map_key, path}}

  defp encoded_public_key(key) when is_atom(key), do: Atom.to_string(key)
  defp encoded_public_key(key) when is_binary(key), do: key
  defp encoded_public_key(_key), do: :unsupported_key

  defp list_shaped?([]), do: true
  defp list_shaped?([_head | _tail]), do: true
  defp list_shaped?(_value), do: false

  defp finite_number?(value),
    do: is_number(value) and value >= -1.0e300 and value <= 1.0e300
end
