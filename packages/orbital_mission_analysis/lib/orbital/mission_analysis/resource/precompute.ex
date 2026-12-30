defmodule Orbital.MissionAnalysis.Resource.Precompute do
  @moduledoc false
  alias Orbital.MissionAnalysis.Budget

  # Buffer only interval descriptors. Neither input callbacks nor budget
  # charges may run ahead of the original ordered reduction.
  def reduce(intervals, pair, model, advance) do
    if function_exported?(model.module, :precompute, 5) do
      intervals
      |> Stream.chunk_every(128)
      |> Stream.flat_map(&Enum.chunk_by(&1, fn {segment, a, b} -> {segment, b > a} end))
      |> Enum.reduce_while(pair, fn chunk, {acc, cache} = pair ->
        [{segment, a, _} | _] = chunk
        remaining = cache.resource.policy.max_evaluations - cache.resource.evaluations

        prepared =
          if length(chunk) > 1 and a == acc.last and remaining >= length(chunk) and
               Budget.replay_gate(length(chunk)) in [:enabled, :fleet] do
            times = [a | Enum.map(chunk, &elem(&1, 2))]
            model.module.precompute(model.session, acc.state, segment, times, remaining)
          else
            []
          end

        consume(chunk, prepared, pair, advance)
      end)
    else
      Enum.reduce_while(intervals, pair, fn interval, pair -> advance.(interval, pair, nil) end)
    end
  end

  defp consume([], [], pair, _), do: {:cont, pair}

  defp consume([interval | rest], rows, pair, advance) do
    {row, tail} =
      case rows do
        [] -> {nil, []}
        [row | tail] -> {row, tail}
      end

    case advance.(interval, pair, row) do
      {:cont, next} -> consume(rest, tail, next, advance)
      {:halt, _} = halt -> halt
    end
  end
end
