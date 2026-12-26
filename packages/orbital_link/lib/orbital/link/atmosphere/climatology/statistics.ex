defmodule Orbital.Link.Atmosphere.Climatology.Statistics do
  @moduledoc false
  alias Orbital.Link.Atmosphere.Climatology.{Grid, Products}

  def bracket(product, p) do
    bounds(Products.probabilities(product), product, p)
  end

  defp bounds([x | _], _, p) when x == p, do: {x, x, 0.0}

  defp bounds([lo, hi | _], _, p) when lo < p and p < hi,
    do: {lo, hi, :math.log(p / lo) / :math.log(hi / lo)}

  defp bounds([x | rest], product, p) when x < p, do: bounds(rest, product, p)
  defp bounds(_, product, p), do: throw({:probability_out_of_range, product, p})

  def lookup(g, key) do
    case Map.fetch(g, key) do
      {:ok, grid} -> grid
      :error -> throw({:missing_grid, key})
    end
  end

  def cloud(g, lat, lon, p), do: cloud_at(cloud_layers(g, p), lat, lon)

  def cloud_layers(g, p) do
    {lo, hi, t} = bracket(:cloud, p)
    {lookup(g, {:cloud, lo}), if(lo != hi, do: lookup(g, {:cloud, hi})), t}
  end

  def cloud_at({low, high, t}, lat, lon) do
    pos = Grid.position(low, lat, lon)
    a = Grid.bilinear(low, pos)
    if high, do: Grid.lerp(a, Grid.bilinear(high, pos), t), else: a
  end

  def gas(g, lat, lon, h, p), do: gas_at(g, gas_layers(g, p), lat, lon, h)
  def gas_layers(g, :mean), do: {layer(g, :mean), nil, nil, 0.0}

  def gas_layers(g, p) do
    {lo, hi, t} = bracket(:gas, p)
    {layer(g, :mean), layer(g, lo), if(lo != hi, do: layer(g, hi)), t}
  end

  defp layer(g, p),
    do:
      {p, lookup(g, {:pressure, p}), lookup(g, {:temperature, p}), lookup(g, {:rho, p}),
       lookup(g, {:column, p})}

  # P.2145 §2. The same corner adjustments apply to means and all levels.
  def gas_at(g, {average, low, high, t}, lat, lon, h) do
    pos = Grid.position(lookup(g, :z), lat, lon)
    {z1, z2, z3, z4} = Grid.cell(g.z, pos)
    dh = {h - z1, h - z2, h - z3, h - z4}

    factors =
      {exponential(dh, Grid.cell(g.ps, pos)), lapse(dh, Grid.cell(g.ts, pos)),
       exponential(dh, Grid.cell(g.vs, pos))}

    mean = gas_layer(average, pos, factors)

    cond do
      high -> {mean, interpolate(gas_layer(low, pos, factors), gas_layer(high, pos, factors), t)}
      low -> {mean, gas_layer(low, pos, factors)}
      true -> {mean, mean}
    end
  end

  defp exponential({a, b, c, d}, {w, x, y, z}),
    do: {:math.exp(-a / w), :math.exp(-b / x), :math.exp(-c / y), :math.exp(-d / z)}

  defp lapse({a, b, c, d}, {w, x, y, z}), do: {a * w, b * x, c * y, d * z}
  defp scaled(pos, {a, b, c, d}, {w, x, y, z}), do: Grid.blend(pos, a * w, b * x, c * y, d * z)

  defp gas_layer({p, pressure, temp, rho, column}, pos, {fp, dt, fv}) do
    {scaled(pos, Grid.cell(pressure, pos), fp), temperature(pos, Grid.cell(temp, pos), dt, p),
     scaled(pos, Grid.cell(rho, pos), fv), scaled(pos, Grid.cell(column, pos), fv)}
  end

  # A few cells in the published cold tail are zero kelvin.
  defp temperature(pos, {a, b, c, d} = values, {w, x, y, z}, p) do
    if a == 0 or b == 0 or c == 0 or d == 0 do
      for {{i, j}, v} <- Enum.zip(Grid.corners(pos), Tuple.to_list(values)),
          v == 0 and active?(pos, i, j) do
        throw({:missing_value, :temperature, p, i + 1, j + 1})
      end
    end

    Grid.blend(pos, a + w, b + x, c + y, d + z)
  end

  defp component(pos, [a, b, c, d], k),
    do: Grid.blend(pos, elem(a, k), elem(b, k), elem(c, k), elem(d, k))

  defp interpolate({a, b, c, d}, {w, x, y, z}, t),
    do: {Grid.lerp(a, w, t), Grid.lerp(b, x, t), Grid.lerp(c, y, t), Grid.lerp(d, z, t)}

  # P.836 Annexes 1 and 2 use a different terrain model at the four
  # reference points, and a different scale height at every probability.
  def vapour(g, lat, lon, h, p) do
    {lo, hi, t} = bracket(:vapour, p)
    grid = lookup(g, {:scale, lo})
    pos = Grid.position(grid, lat, lon)

    offsets =
      for {i, j} <- Grid.corners(pos) do
        {y, x} = Grid.coordinates(grid, i, j)
        {i, j, Grid.bicubic(g.topo, y, x) - h}
      end

    {a, b} = vapour_layer(g, pos, offsets, lo)

    if lo == hi do
      {a, b}
    else
      {c, d} = vapour_layer(g, pos, offsets, hi)
      {Grid.lerp(a, c, t), Grid.lerp(b, d, t)}
    end
  end

  defp vapour_layer(g, pos, offsets, p) do
    scale = lookup(g, {:scale, p})
    rho = lookup(g, {:density, p})
    water = lookup(g, {:water, p})

    corners =
      for {i, j, dh} <- offsets do
        s = Grid.at(scale, i, j)
        r = Grid.at(rho, i, j)
        v = Grid.at(water, i, j)

        cond do
          s > 0 and r >= 0 and v >= 0 ->
            f = :math.exp(dh / s)
            {r * f, v * f}

          active?(pos, i, j) ->
            throw({:missing_value, :vapour, p, i + 1, j + 1})

          true ->
            {0.0, 0.0}
        end
      end

    {component(pos, corners, 0), component(pos, corners, 1)}
  end

  defp active?({i, j, y, x}, r, c), do: abs(i + y - r) < 1 and abs(j + x - c) < 1

  def lognormal(g, lat, lon) do
    pos = Grid.position(lookup(g, :pl), lat, lon)
    pl = Grid.bilinear(g.pl, pos)

    zero =
      Enum.any?(Grid.corners(pos), fn {i, j} ->
        active?(pos, i, j) and Grid.at(g.pl, i, j) <= 0.02
      end)

    if zero do
      %{ml: nil, sl: nil, pl_percent: pl, zero_attenuation: true}
    else
      for {i, j} <- Grid.corners(pos),
          active?(pos, i, j),
          Grid.at(g.ml, i, j) == -32 or Grid.at(g.sl, i, j) == -32 do
        throw({:missing_value, :lognormal, i + 1, j + 1})
      end

      %{
        ml: Grid.bilinear(g.ml, pos),
        sl: Grid.bilinear(g.sl, pos),
        pl_percent: pl,
        zero_attenuation: false
      }
    end
  end
end
