defmodule Orbital.MissionAnalysis.Resource.Precompute do
  @moduledoc false
  alias Orbital.MissionAnalysis.Budget
  alias Orbital.MissionAnalysis.Resource.Battery

  # Buffer only interval descriptors. Neither input callbacks nor budget
  # charges may run ahead of the original ordered reduction.
  def reduce(intervals, pair, model, advance) do
    if chunks = chunks(intervals, model) do
      Enum.reduce_while(chunks, pair, fn chunk, {acc, cache} = pair ->
        remaining = cache.resource.policy.max_evaluations - cache.resource.evaluations
        prepared = prefix(chunk, model, acc, remaining)
        consume(chunk, prepared, pair, advance)
      end)
    else
      Enum.reduce_while(intervals, pair, fn interval, pair -> advance.(interval, pair, nil) end)
    end
  end

  # Model.precompute/5 takes one segment and returns callback functions.
  # The internal battery binding takes mixed segments and returns numeric
  # rows. Both publish only a prefix through the same ordered consumption.
  defp chunks(intervals, %{module: Battery, session: s}), do: Battery.Batch.chunks(intervals, s)

  defp chunks(intervals, model) do
    if function_exported?(model.module, :precompute, 5) do
      intervals
      |> Stream.chunk_every(128)
      |> Stream.flat_map(&Enum.chunk_by(&1, fn {segment, a, b} -> {segment, b > a} end))
    end
  end

  defp prefix(chunk, %{module: Battery, session: s}, acc, remaining),
    do: Battery.Batch.prefix(chunk, acc.state, s, remaining)

  defp prefix([{segment, a, _} | _] = chunk, model, acc, remaining) do
    if length(chunk) > 1 and a == acc.last and remaining >= length(chunk) and
         Budget.replay_gate(length(chunk)) in [:enabled, :fleet] do
      times = [a | Enum.map(chunk, &elem(&1, 2))]
      model.module.precompute(model.session, acc.state, segment, times, remaining)
    else
      []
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
