defmodule Orbital.Activity.Timeline.Sparse do
  @moduledoc false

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
