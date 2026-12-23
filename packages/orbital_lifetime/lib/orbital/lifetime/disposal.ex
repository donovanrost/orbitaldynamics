defmodule Orbital.Lifetime.Disposal do
  @moduledoc false
  alias Orbital.Lifetime.{Orbit, Decay}

  def assess(report, c, contexts, governing) do
    selected = if governing == "all", do: contexts, else: Map.take(contexts, [governing])

    rows =
      Map.new(report["cases"], fn {name, row} ->
        time = row["lifetime_s"]

        {name,
         Map.merge(row, %{"compliant" => time != nil, "margin_s" => time && c.limit - time})}
      end)

    passed = Enum.all?(Map.keys(selected), &rows[&1]["compliant"])

    remedies =
      unless passed do
        ap = Orbit.apogee(c.s) + Orbit.radius()
        speed = speed(ap, c.s.a)
        max_dv = speed - speed(ap, (ap + c.floor + Orbit.radius()) / 2)
        burn = fn dv -> {lower(c.s, dv), c.b} end
        area = fn effective -> {c.s, effective / c.mass} end

        %{
          "delta_v_m_s" => search(selected, burn, 0.0, max_dv, 0.01),
          "effective_area_m2" =>
            search(selected, area, c.b * c.mass, c.max_b * c.mass, c.mass * 1.0e-5)
        }
      end

    Map.merge(report, %{
      "governing" => governing,
      "compliant" => passed,
      "cases" => rows,
      "remedies" => remedies
    })
  end

  defp speed(ap, a), do: 1000 * :math.sqrt(Orbit.mu() * (2 / ap - 1 / a))

  # Tangential retrograde impulse at apogee, preserving the apsidal line.
  def lower(s, dv) when dv == 0, do: s

  def lower(s, dv) do
    ap = Orbit.apogee(s) + Orbit.radius()
    v = (speed(ap, s.a) - dv) / 1000
    a = 1 / (2 / ap - v * v / Orbit.mu())
    e = ap / a - 1
    old = Orbit.eccentricity(s)

    if old == 0,
      do: %{s | a: a, x: e, y: 0.0},
      else: %{s | a: a, x: e * s.x / old, y: e * s.y / old}
  end

  defp search(cases, change, lo, hi, tol) do
    check = fn value ->
      {s, b} = change.(value)
      Enum.all?(cases, fn {_, ctx} -> Decay.run(ctx, s, b, false).hit end)
    end

    if check.(hi) do
      {fail, pass} = bisect(check, lo, hi, tol)
      false = check.(fail)
      true = check.(pass)
      %{"status" => "bracketed", "failing" => fail, "passing" => pass, "tolerance" => tol}
    else
      %{"status" => "infeasible", "upper_bound" => hi}
    end
  end

  defp bisect(_, lo, hi, tol) when hi - lo <= tol, do: {lo, hi}

  defp bisect(check, lo, hi, tol) do
    mid = (lo + hi) / 2
    if check.(mid), do: bisect(check, lo, mid, tol), else: bisect(check, mid, hi, tol)
  end
end
