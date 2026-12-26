defmodule Orbital.Activity.Timeline.Sparse do
  @moduledoc false

  # Index aliases once so a single scan of a source and its metadata can
  # select all relevant projections, including fields shared by two facets.
  def index(families) do
    for {name, keys} <- families, key <- keys, reduce: %{} do
      index -> Map.update(index, key, %{name => true}, &Map.put(&1, name, true))
    end
  end

  def families(activity, index) do
    active = scan(Map.keys(activity), index, %{})

    case activity do
      %{"metadata" => %{} = meta} -> scan(Map.keys(meta), index, active)
      _ -> active
    end
  end

  defp scan([], _, active), do: active

  defp scan([key | rest], index, active) do
    case index do
      %{^key => flags} -> scan(rest, index, Map.merge(active, flags))
      _ -> scan(rest, index, active)
    end
  end

  defmacro include(active, name, projection) do
    quote do
      if is_map_key(unquote(active), unquote(name)), do: unquote(projection), else: %{}
    end
  end

  def present?(activity, inputs) do
    contains?(Map.keys(activity), inputs) or
      case activity do
        %{"metadata" => %{} = metadata} -> contains?(Map.keys(metadata), inputs)
        %{"metadata" => value} when not is_nil(value) -> true
        _ -> false
      end
  end

  defp contains?([], _), do: false
  defp contains?([key | rest], inputs), do: is_map_key(inputs, key) or contains?(rest, inputs)

  # Build a projection from a literal without allocating a wide map of absent
  # fields. Evaluate every expression once and omit only nil, never false or [].
  defmacro map({:%{}, _, fields}) do
    pairs = build(fields, [])
    quote do: :maps.from_list(unquote(pairs))
  end

  defmacro pairs({:%{}, _, fields}, tail) do
    build(fields, tail)
  end

  defp build(fields, tail) do
    Enum.reduce(fields, tail, fn {key, expr}, acc when is_binary(key) ->
      quote generated: true do
        pairs = unquote(acc)

        case unquote(expr) do
          nil -> pairs
          value -> [{unquote(key), value} | pairs]
        end
      end
    end)
  end
end
