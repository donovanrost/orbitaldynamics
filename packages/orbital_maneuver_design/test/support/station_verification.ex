defmodule Orbital.ManeuverDesign.StationVerification do
  @moduledoc false
  alias Orbital.ManeuverDesign.{Goal, StationCases, StationKeeping}
  alias Orbital.Astro.Propagators.Numerical
  alias Orbital.Astro.ForceModels.AtmosphericDrag
  alias Orbital.Foundation.Vector3

  def drag(kind, r, flux, days) do
    {b, s, p} = StationCases.build(kind, days, 0, radius: r, flux: flux)
    b = %{b | forces: [{Numerical.Gravity, []}, List.last(b.forces)]}
    {:ok, sol} = StationKeeping.run(b, s, "bol", p)
    period = 2 * :math.pi() * :math.sqrt(r * r * r / b.mu)
    dt = period / 16
    times = for i <- 0..trunc(b.scenario.duration_s / dt), do: i * dt

    {:ok, arc} =
      Numerical.propagate_at(%{b.scenario | maneuvers: sol.burns}, b.forces, b.integrator, times)

    {_, opts} = List.last(b.forces)

    densities =
      Enum.map(arc.states, fn state ->
        mass =
          Enum.reduce_while(sol.plan["burns"], 50.0, fn row, m ->
            {:ok, epoch} = Orbital.Foundation.Epoch.from_map(row["epoch"])

            if Orbital.Foundation.Epoch.compare(epoch, state.epoch) != :gt,
              do: {:cont, row["mass_after_kg"]},
              else: {:halt, m}
          end)

        sc = %{
          b.scenario.spacecraft
          | propellant_mass_kg: mass - b.scenario.spacecraft.dry_mass_kg
        }

        {:ok, f} = AtmosphericDrag.evaluate(state, sc, b.scenario.central_body, opts)
        v = state.velocity_km_s
        {-Vector3.dot(f.acceleration_km_s2, v) / Vector3.norm(v), f.density_kg_m3}
      end)

    integral =
      Enum.chunk_every(densities, 2, 1, :discard)
      |> Enum.sum_by(fn [{x, _}, {y, _}] -> dt * (x + y) / 2 end)

    density = Enum.sum_by(densities, &elem(&1, 1)) / length(densities)
    last = List.last(arc.states)
    {:ok, a} = Goal.value(last, :a, b.mu)
    speed = :math.sqrt(b.mu / r)
    inventory = speed * (a - r) / (2 * r)
    cost = sol.plan["total_delta_v_km_s"] - inventory
    mass = (50 + sol.checkpoint.mass) / 2

    analytic =
      0.5 * 3.89e-12 * :math.exp(-(r - 6778.1363) / 60) * 0.2 * 2.2 / mass * 1000 *
        :math.pow(speed - 7.292115e-5 * r, 2) * List.last(times)

    %{
      burns: length(sol.burns),
      integral_ratio: cost / integral,
      analytic_ratio: cost / analytic,
      density: density,
      cost: cost
    }
  end

  def drift(slot) do
    {base, sys, policy} =
      StationCases.build("geo", 180, slot, geo: %{eccentricity_target: :free, north_south: false})

    b = %{base | forces: Enum.take(base.forces, 1)}
    {:ok, r} = StationKeeping.run(b, sys, "bol", policy)
    # Include skipped opportunities in the observation span. Exclude the
    # initial capture pair and use a fixed calendar interval at all three slots.
    epoch = Orbital.Foundation.Epoch.to_seconds(b.scenario.initial_state.epoch)
    start = epoch + 2 * 7 * 86400

    rows =
      Enum.filter(
        r.plan["cycles"],
        &(&1["axis"] == "east_west" and &1["control_epoch_s"] >= start)
      )

    span = epoch + r.plan["elapsed_s"] - start
    actual = Enum.sum_by(rows, & &1["delta_v_km_s"]) * 1000 * 31_557_600 / span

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

    {actual, analytic}
  end

  def inclination do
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

    width = 27

    sm = fn data ->
      Enum.chunk_every(data, width, 1, :discard)
      |> Enum.map(fn w ->
        [Enum.sum_by(w, &hd/1) / width, Enum.sum_by(w, &List.last/1) / width]
      end)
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

        {:ok, epoch} = Orbital.Foundation.Epoch.from_map(burn["epoch"])

        {Orbital.Foundation.Epoch.diff(epoch, base.scenario.initial_state.epoch),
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

    {dv, speed * (distance - balance)}
  end

  def eccentricity do
    {base, s, policy} = StationCases.build("geo", 180, 35)
    speed = :math.sqrt(base.mu / 42164) * 1000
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

        factor = 1000 * 31_557_600 / (List.last(rows)["epoch_s"] - hd(rows)["epoch_s"])

        {factor * Enum.sum_by(tl(rows), & &1["delta_v_km_s"]),
         factor *
           Enum.sum_by(tl(rows), &max(abs(&1["seed_sum_km_s"]), abs(&1["seed_difference_km_s"])))}
      end

    {elem(zero, 0) - elem(natural, 0), elem(zero, 1) - elem(natural, 1),
     0.958 * :math.pi() * speed * en}
  end
end
