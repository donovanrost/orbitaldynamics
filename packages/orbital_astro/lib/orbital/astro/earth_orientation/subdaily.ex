defmodule Orbital.Astro.EarthOrientation.Subdaily do
  @moduledoc """
  IERS 2010 sub-daily terms, evaluated on TT. Values are {xp, yp, UT1}
  in arcseconds and seconds, rates per SI second. Derived from IERS Conventions
  software, independently implemented and not endorsed or distributed by IERS.
  See priv/earth_orientation/IERS_CONVENTIONS_LICENSE and the derivation notes.
  """
  alias Orbital.Astro.EarthOrientation.Model
  @default [:ocean_tides, :polar_libration]
  @components @default ++ [:ut1_libration]
  @sources %{ocean_tides: "ORTHO_EOP/CNMTX", polar_libration: "PMSDNUT2", ut1_libration: "UTLIBR"}
  @day 86400
  @zero {0.0, 0.0, 0.0}
  def default, do: @default

  def select(xs) when is_list(xs) do
    if xs -- @components == [],
      do: {:ok, Enum.filter(@components, &(&1 in xs))},
      else: {:error, :invalid_subdaily_components}
  end

  def select(_), do: {:error, :invalid_subdaily_components}
  @doc "Decode a JSON product selection without creating atoms from input."
  def from_map(%{"subdaily" => names}) when is_list(names) do
    components = Map.new(@components, &{Atom.to_string(&1), &1})
    select(Enum.map(names, &Map.get(components, &1)))
  end

  def from_map(%{"subdaily" => _}), do: {:error, :invalid_subdaily_components}
  def from_map(_), do: {:ok, @default}

  def describe(xs), do: Map.take(@sources, xs)

  tables =
    for name <- [:ocean, :orthoweights, :polar_libration, :ut1_libration], into: %{} do
      path = Path.expand("../../../../priv/earth_orientation/#{name}.txt", __DIR__)
      @external_resource path
      rows =
        for line <- File.read!(path) |> String.split("\n", trim: true) do
          line
          |> String.split()
          |> Enum.map(fn s ->
            {v, ""} = Float.parse(s)
            v
          end)
          |> List.to_tuple()
        end

      {name, rows}
    end

  @polar tables.polar_libration
  @axial tables.ut1_libration
  # Fold the symmetric ±2 day samples into each harmonic. AP and BP scale by
  # 2 cos(2f), BM and -AM by 2 sin(2f), for the cosine and negative sine channels.
  @ocean (for {m, h, phase, f} <- tables.ocean do
            {a, b, c, d, e, g} =
              if m == 1,
                do: {0.0298, 0.1408, 0.0805, 0.6002, 0.3025, 0.1517},
                else: {0.0200, 0.0905, 0.0638, 0.3476, 0.1645, 0.0923}

            p = b - 2 * c * :math.cos(2 * f)
            q = d - 2 * e * :math.cos(2 * f) + 2 * g * :math.sin(2 * f)

            weights =
              for {u, v, w, x, y, z} <-
                    Enum.take_every(Enum.drop(tables.orthoweights, trunc(m) - 1), 2),
                  reduce: [] do
                acc -> acc ++ [h * (a * u + p * w + q * y), -h * (a * v + p * x + q * z)]
              end

            List.to_tuple([phase - if(m == 1, do: :math.pi() / 2, else: 0), f | weights])
          end)

  alias Orbital.Astro.EarthOrientation.Interpolation

  def prepare([], _, _, _), do: nil

  def prepare(components, first, last, h) do
    # Projected TAI + 32.184 can straddle a knot relative to split TT.
    start = floor(first / h) - 1

    samples =
      for i <- (start - 2)..(floor(last / h) + 4),
          do: elem(evaluate(components, i * h, false), 0)

    {start * h, h, List.to_tuple(samples)}
  end

  def sample([], _, _, _), do: {@zero, @zero}
  def sample(components, nil, tt, _), do: evaluate(components, tt)

  def sample(components, {first, h, knots}, tt, rates?) do
    if tt >= first and tt < first + (tuple_size(knots) - 5) * h,
      do: Interpolation.sample(knots, tt, first, h, rates?),
      else: evaluate(components, tt)
  end

  def evaluate([], _), do: {@zero, @zero}

  def evaluate(components, tt), do: evaluate(components, tt, true)

  defp evaluate(components, tt, rates?) do
    {x, y, u, dx, dy, du} =
      if :ocean_tides in components,
        do: ocean(51544.5 + tt / @day, rates?),
        else: {0.0, 0.0, 0.0, 0.0, 0.0, 0.0}

    {px, py, pdx, pdy, ut, dut, _} = libration(components, tt, rates?)

    {{(x + px) * 1.0e-6, (y + py) * 1.0e-6, (u + ut) * 1.0e-6},
     {(dx + pdx) * 1.0e-6 / @day, (dy + pdy) * 1.0e-6 / @day, (du + dut) * 1.0e-6 / @day}}
  end

  @doc false
  def ocean(mjd), do: ocean(mjd, true)
  @doc false
  def libration(components, tt), do: libration(components, tt, true)

  for rates? <- [false, true] do
    defp ocean(mjd, unquote(rates?)) do
      days = mjd - 37076.5

      Enum.reduce(@ocean, {0.0, 0.0, 0.0, 0.0, 0.0, 0.0}, fn {p, f, a, b, c, d, e, g},
                                                             {x, y, u, dx, dy, du} ->
        theta = p + :math.fmod(f * days, 2 * :math.pi())
        co = :math.cos(theta)
        si = :math.sin(theta)

        x = x + a * co + b * si
        y = y + c * co + d * si
        u = u + e * co + g * si

        if unquote(rates?) do
          {x, y, u, dx + f * (b * co - a * si), dy + f * (d * co - c * si),
           du + f * (g * co - e * si)}
        else
          {x, y, u, dx, dy, du}
        end
      end)
    end

    # Native header units (microarcseconds, microseconds and derivatives per day).
    # Tabulated excess day length is independently rounded, retained only for comparison.
    defp libration(components, tt, unquote(rates?)) do
      t = Model.centuries(tt)
      gmst = Model.gmst82(tt) + :math.pi()

      dg =
        (3_155_760_000 + 8_640_184.812866 + t * (2 * 0.093104 - 3 * 6.2e-6 * t)) * 2 * :math.pi() /
          @day

      {l, lp, f, d, o} = Model.fundamental(t)
      {dl, dlp, df, dd, do1} = if unquote(rates?), do: Model.lunar_rates(t), else: {0, 0, 0, 0, 0}

      sum = fn rows ->
        Enum.reduce(rows, {0.0, 0.0, 0.0, 0.0}, fn {m, i, j, k, n, r, a, b, c, e},
                                                   {x, y, dx, dy} ->
          arg = m * gmst + i * l + j * lp + k * f + n * d + r * o
          si = :math.sin(arg)
          co = :math.cos(arg)

          x = x + a * si + b * co
          y = y + c * si + e * co

          if unquote(rates?) do
            rate = (m * dg + i * dl + j * dlp + k * df + n * dd + r * do1) / 36525
            {x, y, dx + rate * (a * co - b * si), dy + rate * (c * co - e * si)}
          else
            {x, y, dx, dy}
          end
        end)
      end

      {x, y, dx, dy} = sum.(if :polar_libration in components, do: @polar, else: [])
      {u, lod, du, _} = sum.(if :ut1_libration in components, do: @axial, else: [])
      {x, y, dx, dy, u, du, lod}
    end
  end
end
