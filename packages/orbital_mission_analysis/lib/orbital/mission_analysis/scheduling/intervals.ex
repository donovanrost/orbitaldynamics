defmodule Orbital.MissionAnalysis.Scheduling.Intervals do
  @moduledoc "Half-open occupancy, gap records and fixed-start physical trials."
  alias Orbital.MissionAnalysis.Budget

  def overlap?(a, b, c, d), do: a < d and c < b

  def gap(t, u, _, _, _, acc) when t >= u, do: acc

  def gap(t, u, a, b, ends, acc) do
    kind =
      cond do
        t == a -> "start"
        u == b -> "end"
        MapSet.member?(ends, t) -> "handover"
        true -> "interior"
      end

    [%{"from" => t, "to" => u, "length_s" => u - t, "kind" => kind} | acc]
  end

  def attempt(p, state, evaluate, minimum, stage) do
    row =
      Map.merge(p.row, %{"starts_at_s" => p.start, "ends_at_s" => p.stop, :fixed_session => true})

    case Budget.time_stage(stage, fn -> evaluate.(row, state) end) do
      {:cont, {:ok, _, [%{"reason" => "selected"} | _], _, _} = next} ->
        {:accepted, next, p}

      {:cont, next} when p.stop > p.start + minimum ->
        attempt(%{p | stop: p.start + minimum}, next, evaluate, minimum, stage)

      {:cont, next} ->
        {:refused, next}

      {:halt, error} ->
        error
    end
  end
end
