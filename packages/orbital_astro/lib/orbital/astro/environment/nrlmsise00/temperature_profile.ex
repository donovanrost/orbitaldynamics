defmodule Orbital.Astro.Environment.NRLMSISE00.TemperatureProfile do
  @moduledoc false

  # Hydrostatic integration uses a clamped cubic in reciprocal temperature
  # versus normalized geopotential height. Each interval stores its cubic in
  # local coordinates, so temperature and its integral use the same polynomial.
  def prepare([{top, t_top} | _] = nodes, top_gradient, bottom_gradient, radius) do
    {bottom, t_bottom} = List.last(nodes)
    span = geopotential(bottom, top, radius)

    points =
      Enum.map(nodes, fn {height, temperature} ->
        {geopotential(height, top, radius) / span, 1.0 / temperature}
      end)

    first = -top_gradient * span / (t_top * t_top)
    ratio = (radius + bottom) / (radius + top)
    last = -bottom_gradient * span * ratio * ratio / (t_bottom * t_bottom)
    pieces = polynomial_pieces(points, first, last)
    {top, radius, span, t_top, pieces}
  end

  def evaluate({top, radius, span, t_top, pieces}, height, mass, gravity_at_surface) do
    x = geopotential(height, top, radius) / span
    {reciprocal, integral} = evaluate_pieces(pieces, x, 0.0)
    temperature = 1.0 / reciprocal
    gravity = gravity_at_surface / :math.pow(1.0 + top / radius, 2)
    exponent = min(50.0, mass * gravity * span * integral / 831.4)
    {temperature, t_top * reciprocal * :math.exp(-exponent)}
  end

  def geopotential(height, base, radius),
    do: (height - base) * (radius + base) / (radius + height)

  # Solve for the first derivatives at the knots by continuity of the
  # second derivative. The two endpoint derivatives are prescribed.
  defp polynomial_pieces(points, first, last) do
    intervals =
      Enum.zip_with(points, tl(points), fn {x0, y0}, {x1, y1} ->
        h = x1 - x0
        {x0, y0, h, (y1 - y0) / h}
      end)

    equations =
      Enum.zip_with(intervals, tl(intervals), fn {_, _, left, a}, {_, _, right, b} ->
        {right, 2 * (left + right), left, 3 * (right * a + left * b)}
      end)

    reduced =
      Enum.reduce(equations, [{0.0, first}], fn {lo, diagonal, hi, rhs}, [{c, d} | _] = acc ->
        pivot = diagonal - lo * c
        [{hi / pivot, (rhs - lo * d) / pivot} | acc]
      end)

    slopes = Enum.reduce(reduced, [last], fn {c, d}, [next | _] = acc -> [d - c * next | acc] end)

    Enum.zip_with([intervals, slopes, tl(slopes)], fn [{x, y, h, secant}, a, b] ->
      {x, h, y, a, (3 * secant - 2 * a - b) / h, (a + b - 2 * secant) / (h * h)}
    end)
  end

  defp evaluate_pieces([{start, width, y, a, b, c} | rest], x, accumulated) do
    delta = if rest == [], do: x - start, else: min(x - start, width)
    integral = accumulated + delta * (y + delta * (a / 2 + delta * (b / 3 + delta * c / 4)))

    if x <= start + width or rest == [] do
      {y + delta * (a + delta * (b + delta * c)), integral}
    else
      evaluate_pieces(rest, x, integral)
    end
  end
end
