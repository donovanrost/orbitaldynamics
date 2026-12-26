defmodule Orbital.Astro.MoonReference do
  @moduledoc false
  alias Orbital.Astro.Environment.{AnalyticMoon, Ephemeris, Shadow}
  alias Orbital.Foundation.{Epoch, Vector3}
  alias Vector3, as: V
  @lo -1_577_880_000
  @hi 3_155_716_800
  def window(a, b), do: {Epoch.new!(a, :tdb), Epoch.new!(b, :tdb)}
  def full, do: {@lo, @hi}
  def excerpt, do: {817_819_200, 852_033_600}

  # The direct Sun's basis is linear within a Julian year. At a knot
  # the record to the right supplies the derivative. Keep every stencil
  # in the same segment, including samples immediately before a knot.
  def sun_fit({a, b}) do
    alias Orbital.Astro.Environment.AnalyticSun
    {:ok, h} = AnalyticSun.prepare(window(a, b))
    direct = &AnalyticSun.position(%AnalyticSun{}, &1)
    year = 31_557_600
    step = h.provenance["grid"]["step_s"]

    joins =
      for i <- ceil(a / step)..floor(b / step),
          dt <- [-1, 0, 1],
          t = i * step + dt,
          t >= a and t <= b,
          do: t

    for t <- [a, b | joins] ++ Enum.to_list(a..b//43200), reduce: {0.0, 0.0} do
      {dp, dv} ->
        {p, v} = Ephemeris.state(h, t)
        lo = max(@lo, floor(t / year) * year)
        hi = min(@hi, lo + year)

        rate =
          cond do
            t - 14400 < lo ->
              forward(direct, t, 7200)

            t + 14400 >= hi ->
              forward(direct, t, -7200)

            true ->
              a = V.subtract(direct.(t + 7200), direct.(t - 7200))
              b = V.subtract(direct.(t + 14400), direct.(t - 14400))
              V.scale(V.subtract(V.scale(a, 8), b), 1 / 86400)
          end

        {max(dp, 1000 * distance(p, direct.(t))), max(dv, 1.0e6 * distance(v, rate))}
    end
  end

  defp forward(f, t, h) do
    p = f.(t)
    [a, b, c, d] = for i <- 1..4, do: V.subtract(f.(t + i * h), p)

    V.scale(
      V.add(
        V.subtract(V.scale(a, 48), V.scale(b, 36)),
        V.subtract(V.scale(c, 16), V.scale(d, 3))
      ),
      1 / (12 * h)
    )
  end

  def handles(kernel, a, b) do
    w = window(a, b)
    {:ok, moon} = Ephemeris.prepare(kernel, :moon, :earth, w, axes: :eci_j2000)
    {:ok, fit} = AnalyticMoon.prepare(w)
    {moon, fit}
  end

  def compare(kernel, {a, b}) do
    {moon, fit} = handles(kernel, a, b)

    rows =
      for t <- a..b//43200 do
        {p, v} = Ephemeris.state(moon, t)
        {q, u} = Ephemeris.state(fit, t)
        direct = AnalyticMoon.position(t)
        rate = velocity(t)

        {t,
         errors(p, v, direct, rate) ++
           errors(p, v, q, u) ++ [distance(q, direct) * 1000, distance(rate, u) * 1.0e6]}
      end

    decades =
      Enum.group_by(rows, fn {t, _} -> min(14, div(t - @lo, 315_576_000)) end, &elem(&1, 1))

    {stats(Enum.map(rows, &elem(&1, 1))),
     Map.new(decades, fn {i, r} -> {1950 + i * 10, Enum.map(stats(r), &elem(&1, 0))} end)}
  end

  def velocity(t) when t in [@lo, @hi] do
    h = if t == @lo, do: 20, else: -20
    a = V.subtract(AnalyticMoon.position(t + h), AnalyticMoon.position(t))
    b = V.subtract(AnalyticMoon.position(t + 2 * h), AnalyticMoon.position(t + h))
    V.scale(V.subtract(V.scale(a, 3), b), 1 / (2 * h))
  end

  def velocity(t),
    do: V.scale(V.subtract(AnalyticMoon.position(t + 20), AnalyticMoon.position(t - 20)), 1 / 40)

  defp errors(p, v, q, u) do
    [
      :math.atan2(V.norm(V.cross(p, q)), V.dot(p, q)) * 648_000 / :math.pi(),
      abs(V.norm(p) - V.norm(q)),
      distance(p, q),
      distance(v, u) * 1.0e6
    ]
  end

  defp distance(a, b), do: V.norm(V.subtract(a, b))

  defp stats(rows) do
    n = length(rows)

    Enum.zip_with(rows, fn xs ->
      {Enum.max(xs), :math.sqrt(Enum.reduce(xs, 0.0, &(&1 * &1 + &2)) / n)}
    end)
  end

  # Circular EME2000 examples close to the August shadow axis. The lunar
  # case observes the Sun from the centre of the Moon in March.
  def effects(kernel) do
    {a, b} = excerpt()
    {spk, fit} = handles(kernel, a, b)

    {:ok, sun} =
      Ephemeris.prepare(kernel, :sun, :earth, window(a, b), axes: :eci_j2000, outputs: :position)

    for {name, t0, width, axis, radius} <- [
          {:leo, 839_829_600, 1200, {-3689.6642, -918.5957, 5731.4434}, 6878.0},
          {:geo, 839_859_800, 3600, {-41602.06, -6733.06, 0.0}, 42164.0},
          {:lunar, 825_811_200, 12000, nil, nil}
        ] do
      observer = if axis, do: orbit(axis, radius, t0)

      contacts =
        for moon <- [spk, fit] do
          margins = fn t ->
            s = Ephemeris.position(sun, t)
            m = Ephemeris.position(moon, t)

            {:ok, result} =
              if observer do
                Shadow.contact_margins(observer.(t), s, {m, Shadow.moon_radius_km()})
              else
                Shadow.contact_margins(m, s, {{0, 0, 0}, 6378.137})
              end

            result
          end

          Enum.flat_map(0..2, fn i ->
            f = fn t -> elem(margins.(t), i) end

            for t <- (t0 - width)..(t0 + width - 5)//5,
                f.(t) < 0 != f.(t + 5) < 0,
                do: {i, root(f, t, t + 5)}
          end)
        end

      [ref, approx] = contacts
      true = length(ref) == length(approx)

      shifts =
        Enum.zip_with(ref, approx, fn {i, t}, {j, q} ->
          true = i == j
          {i, t, q - t}
        end)

      acceleration =
        if observer do
          period = 2 * :math.pi() * :math.sqrt(radius * radius * radius / 398_600.4418)

          rows =
            for i <- 0..1439 do
              t = t0 + i * period / 1440
              r = observer.(t)

              [x, y] =
                for h <- [spk, fit],
                    do:
                      Orbital.Astro.ForceModels.ThirdBody.Kernel.evaluate(
                        4902.8001184575496,
                        Ephemeris.position(h, t),
                        r,
                        false
                      )

              error = distance(x, y)
              [error, error / V.norm(x)]
            end

          stats(rows)
        end

      {name, shifts, acceleration}
    end
  end

  defp orbit(axis, r, t0) do
    x = V.scale(axis, r / V.norm(axis))
    pole = if r < 10000, do: {-0.77, 0.59, 0.26}, else: {0, 0, 1}
    tangent = V.cross(pole, x)
    y = V.scale(tangent, r / V.norm(tangent))
    w = :math.sqrt(398_600.4418 / (r * r * r))

    fn t ->
      phase = (t - t0) * w
      V.add(V.scale(x, :math.cos(phase)), V.scale(y, :math.sin(phase)))
    end
  end

  defp root(_, a, b) when b - a < 1.0e-5, do: (a + b) / 2

  defp root(f, a, b) do
    mid = (a + b) / 2
    if f.(a) < 0 == f.(mid) < 0, do: root(f, mid, b), else: root(f, a, mid)
  end
end
