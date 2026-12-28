defmodule Orbital.Bench.Guidance do
  @moduledoc false
  alias Orbital.Attitude.{Law, Motion, Profile}
  alias Orbital.Foundation.{Epoch, Frame, StateVector}
  alias Orbital.Foundation.Quaternion, as: Q
  alias Orbital.Foundation.Vector3, as: V

  @rad :math.pi() / 180
  @mount Q.increment({30, 0, 0})
  @frame Frame.earth_inertial_j2000()
  @law Law.nadir(:none, mount: @mount, source: [orbit: :jerk])
  @mu 398_600.4418
  @a 7200.0
  @e 0.03
  @i 0.7
  @node 0.4
  @arg 0.3
  @m 0.8
  @n :math.sqrt(@mu / (@a * @a * @a))
  @rotation Q.from_euler("ZXZ", {@node / @rad, @i / @rad, @arg / @rad})
  @zero {0.0, 0.0, 0.0}

  def rows do
    input = orbit(55)
    {:ok, end_row} = Law.resolve(@law, input.state, input)
    w = end_row.angular_velocity_deg_s
    preramp = Q.multiply(Q.increment(V.scale(w, -V.norm(w) / 0.2)), end_row.quaternion)
    hold = Q.multiply(Q.increment({-10, -20, 20}), preramp)
    main = plan(point(5, hold, @zero), point(55, end_row.quaternion, w), 1)
    half = plan(point(0, {1, 0, 0, 0}, @zero), point(190, {0, 0, 0, 1}, @zero), 0)
    stress = orbit(60)
    normal = Q.rotate(@rotation, {0, 0, 1})

    stress = %{
      stress
      | acceleration: V.add(stress.acceleration, V.scale(normal, 0.0002)),
        jerk: V.add(stress.jerk, V.scale(normal, -0.000003))
    }

    {:ok, perturbed} = Law.resolve(@law, stress.state, stress)

    [
      ["elements", @mu, @a, @e, @i, @node, @arg, @m],
      ["cone", 30, 31, 0.2 * @rad],
      ["mount" | Tuple.to_list(@mount)],
      ["hold" | Tuple.to_list(hold)]
    ] ++
      timeline(main, [
        Profile.hold(1, 5, hold),
        Profile.motion(main),
        Profile.law(55, 75, @law, :orbit)
      ]) ++
      [["stress", 60] ++ vectors(stress) ++ reference(perturbed)] ++
      timeline(half, [Profile.motion(half)])
  end

  defp point(t, q, w),
    do: %{
      "epoch_s" => t,
      "quaternion_wxyz" => Tuple.to_list(q),
      "angular_velocity_inertial_deg_s" => Tuple.to_list(w)
    }

  defp plan(from, to, settle) do
    {:ok, plan} =
      Motion.transition(from, to, %{
        max_rate_deg_s: 1.0,
        max_accel_deg_s2: 0.1,
        settling_s: settle
      })

    plan
  end

  defp timeline(plan, segments) do
    profile = Profile.new!(@frame, :gps, segments)
    first = hd(segments).start
    last = List.last(segments).stop
    start = plan["source_epoch_s"]
    stop = plan["destination_epoch_s"]
    phases = Enum.filter(plan["phases"], &(&1["ends_after_s"] > &1["starts_after_s"]))

    table =
      for p <- phases, reduce: [["plan", first, start, stop, last, 1.0 * @rad, 0.1 * @rad]] do
        acc ->
          a = p["starts_after_s"]
          b = p["ends_after_s"]

          acc ++
            [
              [p["kind"], a, b] ++ reference(Motion.phase_at(p, 0)),
              ["end", b] ++ reference(Motion.phase_at(p, b - a))
            ]
      end

    joins = [start, stop | Enum.map(Enum.drop(phases, -1), &(start + &1["ends_after_s"]))]

    near =
      for t <- joins,
          delta <- [-1000, 0, 1000],
          ns = round(t * 1.0e9) + delta,
          ns >= first * 1_000_000_000 and ns <= last * 1_000_000_000,
          do: ns

    grid = Enum.map((first * 4)..(last * 4), &(&1 * 250_000_000))
    times = Enum.sort(Enum.uniq(near ++ grid))
    samples = Enum.map(times, &(&1 / 1.0e9))
    source = %{orbit: fn ts -> {:ok, Enum.map(ts, &orbit/1)} end}
    {:ok, rows} = Profile.reference_many(profile, source, samples)
    {:ok, boundaries} = Profile.reference_many(profile, source, Enum.sort(joins))
    exact = for {t, r} <- Enum.zip(Enum.sort(joins), boundaries), do: ["join", t] ++ reference(r)

    table ++
      exact ++
      for {ns, t, row} <- Enum.zip([times, samples, rows]) do
        input = if t >= stop and stop < last, do: vectors(orbit(t)), else: []
        ["sample", ns] ++ input ++ reference(row)
      end
  end

  defp orbit(t) do
    mean = @m + @n * t

    e =
      Enum.reduce(1..8, mean, fn _, x ->
        x - (x - @e * :math.sin(x) - mean) / (1 - @e * :math.cos(x))
      end)

    c = :math.cos(e)
    s = :math.sin(e)
    k = :math.sqrt(1 - @e * @e)
    r = Q.rotate(@rotation, {@a * (c - @e), @a * k * s, 0})
    v = Q.rotate(@rotation, V.scale({-s, k * c, 0}, @a * @n / (1 - @e * c)))
    d = V.norm(r)
    f = -@mu / (d * d * d)

    %{
      state: StateVector.new!(r, v, Epoch.new!(t, :gps), @frame),
      acceleration: V.scale(r, f),
      jerk: V.scale(V.subtract(v, V.scale(r, 3 * V.dot(r, v) / (d * d))), f)
    }
  end

  defp vectors(o),
    do:
      Enum.flat_map(
        [o.state.position_km, o.state.velocity_km_s, o.acceleration, o.jerk],
        &Tuple.to_list/1
      )

  defp reference(r),
    do:
      Tuple.to_list(r.quaternion) ++
        Tuple.to_list(V.scale(r.angular_velocity_deg_s, @rad)) ++
        Tuple.to_list(V.scale(r.angular_acceleration_deg_s2, @rad))
end
