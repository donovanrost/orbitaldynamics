defmodule Orbital.Astro.Tides.Phases do
  @moduledoc false
  alias Orbital.Astro.Tides.Arguments

  def cos_sin(k, offset, angles) do
    theta = Arguments.angle(k, angles) + offset
    {:math.cos(theta), :math.sin(theta)}
  end

  def at(k, offset, angles, rates) do
    {c, s} = cos_sin(k, offset, angles)
    omega = Arguments.angle(k, rates)
    {c, s, -s * omega, c * omega}
  end

  def multipliers(<<a, b, sep, c, d, e>>) when sep in [?., ?,],
    do: multipliers(<<?0, a, b, sep, c, d, e>>)

  def multipliers(<<a, b, c, sep, d, e, f>>) when sep in [?., ?,] and a in ?0..?9 do
    case Enum.map([b, c, d, e, f], &digit/1) do
      [u, v, w, x, y]
      when is_integer(u) and is_integer(v) and is_integer(w) and is_integer(x) and is_integer(y) ->
        {a - ?0, u - 5, v - 5, w - 5, x - 5, y - 5}

      _ ->
        nil
    end
  end

  def multipliers(_), do: nil
  defp digit(c) when c in ?0..?9, do: c - ?0
  defp digit(c) when c in ?a..?f, do: c - ?a + 10
  defp digit(c) when c in ?A..?F, do: c - ?A + 10
  defp digit(_), do: nil
end
