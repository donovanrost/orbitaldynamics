defmodule Orbital.Link.Optical.Cloud do
  @moduledoc """
  UTC cloud-free line-of-sight probabilities and site diversity. A schedule
  uses ordered half-open intervals on the same seconds axis as the scan.
  Gaps mean blocked service. No calendar or data is fetched by the library.
  """
  alias Orbital.Foundation.Arguments
  defp probability(p), do: Arguments.number!(p, :probability, 0, 1)

  @doc "Prepare twelve monthly probabilities or twelve lists of 24 UTC hourly values."
  def table(months) when is_list(months) and length(months) == 12 do
    hourly = is_list(hd(months))

    for row <- months do
      case row do
        values when hourly and is_list(values) and length(values) == 24 ->
          List.to_tuple(Enum.map(values, &probability/1))

        p when not hourly ->
          probability(p)

        _ ->
          raise ArgumentError, "inconsistent cloud table"
      end
    end
    |> List.to_tuple()
  end

  def table(_), do: raise(ArgumentError, "expected twelve months")

  @doc "Look up a UTC instant."
  def at(table, %DateTime{utc_offset: 0, std_offset: 0} = utc) do
    case elem(table, utc.month - 1) do
      row when is_tuple(row) -> elem(row, utc.hour)
      p -> p
    end
  end

  @doc "Generate a schedule between integer analysis seconds, given the UTC epoch of second zero."
  def schedule(table, %DateTime{utc_offset: 0, std_offset: 0} = origin, start, stop)
      when is_integer(start) and is_integer(stop) and stop > start do
    build(table, origin, start * 1.0, stop * 1.0, [])
  end

  defp build(_, _, t, t, acc), do: Enum.reverse(acc)

  defp build(table, epoch, t, stop, acc) do
    utc = DateTime.add(epoch, round(t * 1.0e6), :microsecond)
    p = at(table, utc)

    edge =
      if is_tuple(elem(table, 0)) do
        DateTime.add(%{utc | minute: 0, second: 0, microsecond: {0, 0}}, 3600)
      else
        utc
        |> DateTime.to_date()
        |> Date.end_of_month()
        |> Date.add(1)
        |> DateTime.new!(~T[00:00:00])
      end

    e = min(stop, DateTime.diff(edge, epoch, :microsecond) / 1.0e6)

    acc =
      case acc do
        [{a, ^t, ^p} | tail] -> [{a, e, p} | tail]
        _ -> [{t, e, p} | acc]
      end

    build(table, epoch, e, stop, acc)
  end

  @doc "Validate caller intervals and normalize to doubles."
  def intervals(rows) do
    {values, _} =
      Enum.map_reduce(rows, -1.0e15, fn {s, e, p}, last ->
        s = Arguments.number!(s, :start_s, last, 1.0e15)
        e = Arguments.number!(e, :end_s, s, 1.0e15)
        if e == s, do: raise(ArgumentError, "empty schedule interval")
        {{s, e, probability(p)}, e}
      end)

    values
  end

  @doc "Probability at least one site is clear, given independent regions of {common_weight, probabilities}."
  def diversity(regions) do
    Enum.reduce(regions, 0.0, fn {w, ps}, total ->
      w = probability(w)

      {independent, common} =
        Enum.reduce(ps, {0.0, 0.0}, fn p, {acc, best} ->
          p = probability(p)
          {acc + (1 - acc) * p, max(best, p)}
        end)

      total + (1 - total) * (independent + w * (common - independent))
    end)
  end

  @doc "Split nominal {start, end, rate} segments and weight service by clear probability."
  def weight(segments, schedule), do: split(segments, schedule, [])
  defp split([], _, acc), do: Enum.reverse(acc)
  defp split(_, [], acc), do: Enum.reverse(acc)

  defp split([{s, e, r} | tail] = rows, [{a, b, p} | rest] = schedule, acc) do
    l = max(s, a)
    h = min(e, b)
    acc = if h > l and p > 0, do: [{l, h, r * p} | acc], else: acc
    split(if(e <= b, do: tail, else: rows), if(b <= e, do: rest, else: schedule), acc)
  end
end
