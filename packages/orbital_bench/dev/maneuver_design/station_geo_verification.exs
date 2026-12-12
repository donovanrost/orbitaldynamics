alias Orbital.ManeuverDesign.{StationCases, StationKeeping}

for slot <- [35, 75, 165] do
  {base, sys, policy} =
    StationCases.build("geo", 180, slot, geo: %{eccentricity_target: :free, north_south: false})

  b = %{base | forces: Enum.take(base.forces, 1)}
  {:ok, r} = StationKeeping.run(b, sys, "bol", policy)
  rows = Enum.filter(r.plan["cycles"], & &1["axis"]) |> Enum.drop(2)
  span = List.last(rows)["epoch_s"] - hd(rows)["epoch_s"]
  actual = Enum.sum_by(tl(rows), & &1["delta_v_km_s"]) * 1000 * 31_557_600 / span

  # Independently estimate local acceleration from three one-day means on a burn-free arc.
  half = 3.5 * 86400
  times = for center <- [0, half, 2 * half], j <- 0..64, do: center + 86164.0905 * j / 64

  {:ok, ref} =
    Orbital.Astro.Propagators.Numerical.propagate_at(b.scenario, b.forces, b.integrator, times)

  [l0, l1, l2] =
    Enum.zip(ref.states, times)
    |> Enum.chunk_every(65)
    |> Enum.map(fn window ->
      Enum.with_index(window)
      |> Enum.sum_by(fn {{state, t}, i} ->
        {x, y, _} = state.position_km
        l = :math.atan2(y, x) - 7.292115e-5 * t
        :math.atan2(:math.sin(l), :math.cos(l)) * if(i in [0, 64], do: 0.5, else: 1) / 64
      end)
    end)

  acceleration = (l2 - 2 * l1 + l0) / (half * half)
  analytic = abs(acceleration) * 42164 / 3 * 1000 * 31_557_600

  if abs(actual - analytic) > max(0.1, analytic * 0.1),
    do: raise("drift-only annual cost outside tolerance")

  IO.inspect({slot, actual, analytic, acceleration})
end

alias Orbital.ManeuverDesign.Goal

alias Orbital.Astro.Propagators.Numerical
period = 86164.0905
{base, s, policy} = StationCases.build("geo", 365, 35)
{:ok, sol} = StationKeeping.run(base, s, "bol", policy)
# Compare secular plane motion over aligned complete one-day averaging windows.
n = 16
count = trunc(base.scenario.duration_s / period)
times = for j <- 0..(count * n), do: period * j / n

means = fn burns ->
  {:ok, arc} =
    Numerical.propagate_at(
      %{base.scenario | maneuvers: burns},
      base.forces,
      base.integrator,
      times
    )

  for window <- Enum.chunk_every(arc.states, n + 1, n, :discard) do
    for q <- [:hx, :hy] do
      Enum.with_index(window)
      |> Enum.sum_by(fn {s, j} ->
        {:ok, v} = Goal.value(s, q, base.mu)
        v * 2 * if(j in [0, n], do: 0.5, else: 1) / n
      end)
    end
  end
end

free = means.([])
controlled = means.(sol.burns)
speed = :math.sqrt(base.mu / 42164) * 1000

for width <- [27] do
  sm = fn data ->
    Enum.chunk_every(data, width, 1, :discard)
    |> Enum.map(fn w -> [Enum.sum_by(w, &hd/1) / width, Enum.sum_by(w, &List.last/1) / width] end)
    |> Enum.take_every(width)
  end

  f = sm.(free)
  g = sm.(controlled)

  {distance, balance} =
    Enum.zip(Enum.chunk_every(f, 2, 1, :discard), Enum.chunk_every(g, 2, 1, :discard))
    |> Enum.reduce({0, 0}, fn {[[x, y], [u, v]], [[a, b], [c, d]]}, {total, inventory} ->
      dx = u - x
      dy = v - y
      norm = :math.sqrt(dx * dx + dy * dy)
      {total + norm, inventory + ((c - a) * dx + (d - b) * dy) / norm}
    end)

  impulses =
    for {r, idx} <- Enum.with_index(sol.plan["cycles"], 1), r["axis"] == "north_south" do
      burn = Enum.find(sol.plan["burns"], &(&1["id"] == "cycle-#{idx}"))

      {burn["epoch_s"] - base.scenario.initial_state.epoch.seconds_since_j2000,
       r["delta_v_km_s"] * 1000}
    end

  # Apply the identical moving-average window to the cumulative maneuver ledger.
  ledger =
    for j <- 0..(length(free) - 1),
        do: Enum.sum_by(impulses, fn {t, d} -> if t < (j + 0.5) * period, do: d, else: 0 end)

  ledger =
    ledger
    |> Enum.chunk_every(width, 1, :discard)
    |> Enum.map(&(Enum.sum(&1) / width))
    |> Enum.take_every(width)

  dv = List.last(ledger) - hd(ledger)

  if abs(dv / (speed * (distance - balance)) - 1) > 0.03,
    do: raise("secular inclination budget outside tolerance")

  IO.inspect(
    {width, dv, speed * distance, speed * (distance - balance),
     dv / (speed * (distance - balance))}
  )
end

{base, s, policy} = StationCases.build("geo", 180, 35)
en = 1.5 * (1361 / 299_792_458) * 1.3 * 0.01 / (speed * (2 * :math.pi() / 31_557_600))

[zero, natural] =
  for ec <- [0.0, en] do
    {m, opts} = policy
    b = %{base | forces: [{Numerical.Gravity, []}, List.last(base.forces)]}

    {:ok, r} =
      StationKeeping.run(
        b,
        s,
        "bol",
        {m, %{opts | eccentricity_target: ec} |> Map.put(:north_south, false)}
      )

    rows = Enum.filter(r.plan["cycles"], &(&1["axis"] == "east_west")) |> Enum.drop(2)

    actual =
      Enum.sum_by(tl(rows), & &1["delta_v_km_s"]) * 1000 * 31_557_600 /
        (List.last(rows)["epoch_s"] - hd(rows)["epoch_s"])

    IO.inspect({:ecc, ec, en, actual, :math.pi() * speed * (en - ec)})
    actual
  end

if abs((zero - natural) / (:math.pi() * speed * en) - 1) > 0.20,
  do: raise("eccentricity-control cost outside tolerance")
