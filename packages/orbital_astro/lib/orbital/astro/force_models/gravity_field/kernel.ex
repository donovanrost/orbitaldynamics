defmodule Orbital.Astro.ForceModels.GravityField.Kernel do
  @moduledoc false

  # Exterior solid harmonics use the geodetic (positive sectoral) phase.
  # A Cartesian derivative raises degree by one. Move its three order shifts
  # onto the coefficients during preparation so every channel shares one basis.
  def prepare(coefficients, degree, order, radius, mu, outputs \\ :both) do
    [x, y, _z] = derivatives = derivatives(coefficients)
    first = Enum.map(derivatives, &scale(&1, mu / (radius * radius)))

    kernel =
      if outputs in [:both, :acceleration] do
        %{radius: radius, acceleration: columns(first, degree + 1, order + 1)}
      else
        %{radius: radius}
      end

    if outputs in [:both, :partials] do
      [xx, xy, xz] = derivatives(x)
      [_, yy, yz] = derivatives(y)
      second = Enum.map([xx, xy, xz, yy, yz], &scale(&1, mu / (radius * radius * radius)))
      Map.put(kernel, :partials, columns(first ++ second, degree + 2, order + 2))
    else
      kernel
    end
  end

  defp scale(map, factor),
    do: Map.new(map, fn {key, {c, s}} -> {key, {c * factor, s * factor}} end)

  defp derivatives(input) do
    Enum.map([:x, :y, :z], fn axis ->
      Enum.reduce(input, %{}, fn {{n, m}, {c, s}}, acc ->
        ratio = (2 * n + 1) / (2 * n + 3)
        upper = :math.sqrt(ratio * (n + m + 2) * (n + m + 1) * if(m == 0, do: 0.5, else: 1.0))
        upper = if m == 0, do: upper, else: upper / 2

        lower =
          0.5 * :math.sqrt(ratio * (n - m + 2) * (n - m + 1) * if(m == 1, do: 2.0, else: 1.0))

        case axis do
          :z ->
            k = -:math.sqrt(ratio * (n - m + 1) * (n + m + 1))
            add(acc, n + 1, m, k * c, k * s)

          :x ->
            acc
            |> add(n + 1, m + 1, -upper * c, -upper * s)
            |> add(n + 1, m - 1, lower * c, lower * s)

          :y ->
            acc
            |> add(n + 1, m + 1, upper * s, -upper * c)
            |> add(n + 1, m - 1, lower * s, -lower * c)
        end
      end)
    end)
  end

  defp add(acc, _, -1, _, _), do: acc
  defp add(acc, n, 0, c, _s), do: Map.update(acc, {n, 0}, {c, 0.0}, fn {a, _} -> {a + c, 0.0} end)
  defp add(acc, n, m, c, s), do: Map.update(acc, {n, m}, {c, s}, fn {a, b} -> {a + c, b + s} end)

  defp columns(channels, degree, order) do
    for m <- 0..min(order, degree) do
      diagonal = :math.sqrt((2 * m + 3) / (2 * m + 2) * if(m == 0, do: 2.0, else: 1.0))

      rows =
        for n <- m..degree do
          # The first row consumes the sectoral seed. Its first recurrence
          # multiplier is chosen so the already-computed seed passes through.
          {a, b} =
            if n == m do
              {0.0, 0.0}
            else
              den = (n - m) * (n + m)

              {:math.sqrt((2 * n + 1) * (2 * n - 1) / den),
               :math.sqrt((2 * n + 1) * ((n - 1) * (n - 1) - m * m) / ((2 * n - 3) * den))}
            end

          coeff =
            Enum.flat_map(channels, fn channel ->
              {c, s} = Map.get(channel, {n, m}, {0.0, 0.0})
              [c, s]
            end)

          {a, b, List.to_tuple(coeff)}
        end

      {diagonal, rows}
    end
  end

  # Generate fixed-width dot products for the two output layouts.
  for {name, count} <- [acceleration: 3, partials: 8] do
    rows = :"#{name}_rows"
    cols = :"#{name}_columns"
    sums = Macro.generate_arguments(count, __MODULE__)

    updated =
      for {var, i} <- Enum.with_index(sums) do
        quote do:
                unquote(var) + elem(var!(coeff), unquote(2 * i)) * var!(real) +
                  elem(var!(coeff), unquote(2 * i + 1)) * var!(imag)
      end

    def unquote(name)(kernel, {x, y, z}) do
      r2 = x * x + y * y + z * z

      if r2 > 0 do
        k = kernel.radius / r2
        args = {x * k, y * k, z * k, kernel.radius * k}

        unquote(cols)(
          Map.fetch!(kernel, unquote(name)),
          args,
          kernel.radius / :math.sqrt(r2),
          0.0,
          unquote(Macro.escape(List.duplicate(0.0, count) |> List.to_tuple()))
        )
      else
        {:error, {:invalid_state, :position_km}}
      end
    end

    defp unquote(cols)([], _, _, _, sums), do: sums

    defp unquote(cols)(
           [{d, [{_, _, coeff} | rest]} | columns],
           {x, y, z, q} = args,
           real,
           imag,
           {unquote_splicing(sums)}
         ) do
      sums = unquote(rows)(rest, z, q, real, imag, 0.0, 0.0, {unquote_splicing(updated)})
      unquote(cols)(columns, args, d * (x * real - y * imag), d * (x * imag + y * real), sums)
    end

    defp unquote(rows)([], _, _, _, _, _, _, sums), do: sums

    defp unquote(rows)([{a, b, coeff} | rows], z, q, r1, i1, r2, i2, {unquote_splicing(sums)}) do
      az = a * z
      bq = b * q
      real = az * r1 - bq * r2
      imag = az * i1 - bq * i2
      unquote(rows)(rows, z, q, real, imag, r1, i1, {unquote_splicing(updated)})
    end
  end
end
