defmodule Orbital.MissionAnalysis.ReportStream.Dictionary do
  @moduledoc false

  # Object keys are transmitted on first use, then addressed by their position
  # in the file's shape table. Negative tags distinguish arrays, references
  # and sparse maps from positional objects. Scalar values are literal JSON.
  @array -1
  @reference -2
  @sparse -3
  @max_shapes 4096
  @shape_budget 2_097_152
  @frame_limit 16_777_216
  @max_depth 128

  # Assign slots in postorder. The reader can infer definitions without any
  # wire overhead. Large maps use their own generation so a stream of small
  # evidence rows cannot evict a shared request domain.
  @small {0, 131_072, 67_108_864}
  @large {131_072, 256, 8_388_608}
  @empty {%{}, 0}

  defstruct shapes: %{},
            shape_bytes: 0,
            small: @empty,
            large: @empty,
            total: 0,
            remaining: @frame_limit

  def encode(value, dict) do
    {encoded, state, weight} = pack(value, dict, 0)
    {encoded, charge(state, weight)}
  end

  def decode(value, dict) do
    {decoded, state, weight} = unpack(value, dict, 0)
    {decoded, %{state | remaining: @frame_limit, total: state.total + weight}}
  end

  # Debit the whole frame as we descend. Checking each subtree separately
  # would let a deeply nested frame allocate several full budgets before a
  # parent rejected the sum.
  defp spend(state, weight) do
    if weight > state.remaining, do: invalid("expanded frame too large")
    %{state | remaining: state.remaining - weight}
  end

  defp charge(state, weight) do
    check_weight(weight)
    %{state | total: state.total + weight}
  end

  defp check_weight(n) when n > @frame_limit, do: invalid("expanded frame too large")
  defp check_weight(n), do: n

  defp scalar(v) when is_binary(v), do: 1 + byte_size(v)
  defp scalar(v) when is_number(v) or is_boolean(v) or v == :null, do: 1
  defp scalar(_), do: invalid("invalid scalar")

  defp pack(_, _, depth) when depth > @max_depth, do: invalid("nesting too deep")

  defp pack(value, state, depth) when is_map(value) or is_list(value) do
    {cache, _} = if is_map(value) and map_size(value) >= 256, do: state.large, else: state.small

    case Map.fetch(cache, value) do
      {:ok, {slot, weight}} ->
        {[@reference, slot], state, weight}

      :error ->
        {wire, state, weight} = container(value, state, depth + 1)
        {wire, remember(state, value, weight, :write), weight}
    end
  end

  defp pack(value, state, _), do: {value, state, scalar(value)}

  defp container(list, state, depth) when is_list(list) do
    {values, state, weight} = children(list, state, depth, 1, &pack/3)
    {[@array | values], state, weight}
  end

  defp container(map, state, depth) do
    keys = Enum.sort(Map.keys(map))
    {shape, cost, state} = encode_shape(keys, state)
    values = Enum.map(keys, &Map.fetch!(map, &1))
    {items, state, weight} = children(values, state, depth, cost, &pack/3)
    row = [shape | items]
    {if(map_size(map) >= 16, do: sparse(row, items), else: row), state, weight}
  end

  defp sparse([shape | _] = row, values) do
    if Enum.all?(values, &(not is_list(&1))) do
      {default, count} =
        values |> Enum.frequencies() |> Enum.min_by(fn {v, n} -> {-n, :json.encode(v)} end)

      if count * 2 >= length(values) do
        overrides =
          for {v, i} <- Enum.with_index(values), v !== default, reduce: [] do
            acc -> [v, i | acc]
          end

        candidate = [@sparse, shape, default | Enum.reverse(overrides)]
        if bytes(candidate) < bytes(row), do: candidate, else: row
      else
        row
      end
    else
      row
    end
  end

  defp bytes(value), do: IO.iodata_length(:json.encode(value))

  defp encode_shape(keys, state) do
    case Map.fetch(state.shapes, keys) do
      {:ok, {id, cost}} ->
        {id, cost, state}

      :error ->
        cost = shape_cost(keys)
        {keys, cost, add_shape(state, keys, {map_size(state.shapes), cost}, cost)}
    end
  end

  defp shape_cost(keys), do: Enum.reduce(keys, 1, fn key, sum -> sum + 1 + byte_size(key) end)

  defp add_shape(state, key, value, cost) do
    if map_size(state.shapes) < @max_shapes and state.shape_bytes + cost <= @shape_budget do
      %{state | shapes: Map.put(state.shapes, key, value), shape_bytes: state.shape_bytes + cost}
    else
      state
    end
  end

  defp remember(state, value, weight, direction)
       when weight in 80..4096 or (is_map(value) and map_size(value) >= 256 and weight <= 262_144) do
    {key, {base, limit, budget}} =
      if is_map(value) and map_size(value) >= 256, do: {:large, @large}, else: {:small, @small}

    {cache, used} = Map.fetch!(state, key)

    {cache, used} =
      if map_size(cache) >= limit or used + weight > budget, do: @empty, else: {cache, used}

    slot = base + map_size(cache)

    cache =
      case direction do
        :write -> Map.put(cache, value, {slot, weight})
        :read -> Map.put(cache, slot, {value, weight})
      end

    Map.put(state, key, {cache, used + weight})
  end

  defp remember(state, _, _, _), do: state

  defp children(values, state, depth, initial, fun) do
    {items, {state, weight}} =
      Enum.map_reduce(values, {state, initial}, fn item, {s, total} ->
        {value, s, cost} = fun.(item, s, depth)
        {value, {s, check_weight(total + cost)}}
      end)

    {items, state, weight}
  end

  defp unpack(_, _, depth) when depth > @max_depth, do: invalid("nesting too deep")

  defp unpack([@reference, id], state, _) when is_integer(id) and id >= 0 do
    {cache, _} = if id >= elem(@large, 0), do: state.large, else: state.small
    {value, weight} = Map.get(cache, id) || invalid("undefined reference")
    {value, spend(state, weight), weight}
  end

  defp unpack([@array | values], state, depth) do
    {list, state, weight} = children(values, spend(state, 1), depth + 1, 1, &unpack/3)
    {list, remember(state, list, weight, :read), weight}
  end

  defp unpack([@sparse, shape, default | overrides], state, _) do
    {keys, cost, state} = decode_shape(shape, state)
    size = length(keys)
    unit = scalar(default)
    {changes, delta} = changes(overrides, size, -1, %{}, 0, unit)
    weight = cost + size * unit + delta
    state = spend(state, weight)
    map = keys |> Enum.with_index() |> Map.new(fn {k, i} -> {k, Map.get(changes, i, default)} end)
    {map, remember(state, map, weight, :read), weight}
  end

  defp unpack([shape | values], state, depth) do
    {keys, cost, state} = decode_shape(shape, state)
    unless length(keys) == length(values), do: invalid("shape arity mismatch")
    {items, state, weight} = children(values, spend(state, cost), depth + 1, cost, &unpack/3)
    map = Map.new(Enum.zip(keys, items))
    {map, remember(state, map, weight, :read), weight}
  end

  defp unpack(value, state, _) do
    weight = scalar(value)
    {value, spend(state, weight), weight}
  end

  defp changes([], _, _, acc, delta, _), do: {acc, delta}

  defp changes([i, v | rest], size, last, acc, delta, unit)
       when is_integer(i) and i > last and i < size do
    changes(rest, size, i, Map.put(acc, i, v), delta + scalar(v) - unit, unit)
  end

  defp changes(_, _, _, _, _, _), do: invalid("invalid override index")

  defp decode_shape(keys, state) when is_list(keys) do
    unless Enum.all?(keys, &is_binary/1) and keys == Enum.dedup(Enum.sort(keys)),
      do: invalid("invalid shape keys")

    cost = shape_cost(keys)
    {keys, cost, add_shape(state, map_size(state.shapes), {keys, cost}, cost)}
  end

  defp decode_shape(id, state) when is_integer(id) and id >= 0 do
    {keys, cost} = Map.get(state.shapes, id) || invalid("undefined shape")
    {keys, cost, state}
  end

  defp decode_shape(_, _), do: invalid("invalid shape")
  defp invalid(reason), do: raise(ArgumentError, "invalid report dictionary: #{reason}")
end
