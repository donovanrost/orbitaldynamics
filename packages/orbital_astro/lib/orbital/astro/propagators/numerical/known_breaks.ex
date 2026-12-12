defmodule Orbital.Astro.Propagators.Numerical.KnownBreaks do
  @moduledoc false

  def attach(rhs, forces) do
    callbacks =
      for {m, p} <- forces,
          function_exported?(m, :known_breaks, 1),
          callback = m.known_breaks(p),
          is_function(callback, 2),
          do: callback

    case callbacks do
      [] -> rhs
      _ -> {:known_breaks, rhs, callbacks}
    end
  end

  def next(callbacks, t, limit) do
    Enum.reduce(callbacks, nil, fn f, best ->
      case f.(t, limit) do
        b when is_number(b) and b > t and b <= limit -> if best, do: min(b, best), else: b
        b when is_number(b) and b < t and b >= limit -> if best, do: max(b, best), else: b
        _ -> best
      end
    end)
  end

  # All stage evaluations landing at the stop use its left limit, including
  # the dense endpoint derivative. A fresh segment starts on the right.
  def left({rhs, switches}, stop), do: {left(rhs, stop), switches}

  def left(rhs, stop) do
    before = previous_float(stop * 1.0)
    fn t, r, v -> rhs.(min(t, before), r, v) end
  end

  defp previous_float(value) when value == 0, do: -5.0e-324

  defp previous_float(value) do
    <<bits::64>> = <<value::float>>
    <<prev::float>> = <<bits + if(value > 0, do: -1, else: 1)::64>>
    prev
  end
end
