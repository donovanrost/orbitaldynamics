Code.require_file("../../../../../orbital_attitude/dev/keep_out_truth.exs", __DIR__)

defmodule Orbital.MissionAnalysis.Path.ClearanceTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.Environment.{Ephemeris, FixedEnvironment, Moon}
  alias Orbital.Astro.SphericalScene
  alias Orbital.Foundation.{CentralBody, Epoch, Frame, Pointing, Quaternion, StateVector, Vector3}
  alias Orbital.Attitude.Motion
  alias Orbital.MissionAnalysis.Path.{Checks.Angular, Clearance, Result}

  @t 820_500_000.0
  @kernel Path.expand(
            "../../../../../orbital_astro/test/fixtures/ephemeris/de440s-excerpt.bsp",
            __DIR__
          )

  setup_all do
    frame = Frame.earth_inertial_j2000()
    first = Epoch.new!(@t, :tdb)

    env =
      FixedEnvironment.new!(frame, first,
        sun_direction: {0, 1, 0},
        rotation_angle_rad: 0,
        rotation_rate_rad_s: 0,
        starts_at_s: @t,
        ends_at_s: @t + 5
      )

    scene = SphericalScene.new!(CentralBody.earth(), frame, :tdb, {FixedEnvironment, env})
    {:ok, kernel} = Ephemeris.load(@kernel)

    {:ok, moon} =
      Ephemeris.prepare(kernel, :moon, :earth, {first, Epoch.add(first, 5)}, axes: :eci_j2000)

    %{scene: SphericalScene.with_moon!(scene, moon)}
  end

  test "detour clears an equatorial circular J2 limb, Sun and lunar disc", %{scene: scene} do
    body = scene.body
    radius = 6978.0
    # On the equator the J2 acceleration is radial and constant in magnitude.
    n =
      :math.sqrt(
        body.mu_km3_s2 / :math.pow(radius, 3) *
          (1 + 1.5 * body.j2 * :math.pow(body.equatorial_radius_km / radius, 2))
      )

    state_at = fn t ->
      theta = (t - @t) * n
      r = {-radius * :math.cos(theta), -radius * :math.sin(theta), 0}
      v = {radius * n * :math.sin(theta), -radius * n * :math.cos(theta), 0}
      {:ok, StateVector.new!(r, v, Epoch.new!(t, :tdb), scene.frame)}
    end

    cells =
      for i <- 0..4, into: <<>> do
        {:ok, s} = state_at.(@t + i + 0.5)
        {x, y, z} = s.position_km

        <<@t + i::float-native, @t + i + 1::float-native, x::float-native, y::float-native,
          z::float-native, radius * n / 2 + 1.0e-6::float-native>>
      end

    rules =
      for {kind, axis, lo} <- [
            {"body_limb", {1, 0, 0}, 0},
            {"sun", {0, 0, 1}, 5},
            {"moon_limb", {0, 1, 0}, 2}
          ] do
        session = rule(scene, kind, lo, 180)

        %{
          id: kind,
          axis: axis,
          low: lo,
          high: 180,
          reference: Angular.cone_reference(session, cells, state_at)
        }
      end

    pose = fn angle, t ->
      %{
        "epoch_s" => t,
        "quaternion_wxyz" => Tuple.to_list(Quaternion.increment({0, 0, angle})),
        "angular_velocity_inertial_deg_s" => [0, 0, 0]
      }
    end

    limits = %{
      max_rate_deg_s: 120,
      max_accel_deg_s2: 500,
      settling_s: 0,
      keep_out: Motion.KeepOut.new!(rules)
    }

    assert {:ok, p} = Motion.transition(pose.(-75, @t), pose.(75, @t + 5), limits)
    assert p["keep_out"]["status"] == "detoured"
    assert KeepOutTruth.verify(p, rules) > 0

    assert :unknown ==
             Clearance.cone_bound(
               binary_part(cells, 48, 192),
               rule(scene, "body_limb", 0, 180),
               @t,
               @t + 3
             )
  end

  defp phase(q, w, a) do
    %{
      "kind" => "slew",
      "starts_after_s" => 0,
      "ends_after_s" => 5,
      "quaternion_wxyz" => Tuple.to_list(q),
      "angular_velocity_inertial_deg_s" => [0, 0, w],
      "angular_acceleration_inertial_deg_s2" => [0, 0, a]
    }
  end

  defp rule(scene, kind, low, high),
    do: %{scene: scene, kind: kind, low: low, high: high, axis: {0, 0, 1}}

  test "every certified subspan passes a 10 ms replay and refutations have a failing sample", %{
    scene: scene
  } do
    outcomes =
      for kind <- ["body_limb", "moon_limb"],
          r <- [6800, 12000, 42164],
          offset <- [0.0, 0.000000001, 0.9, 45.0, 120.0, 179.999999999, 180.0],
          {w, a} <- [{0, 5}, {-15, 3}, {80, 0}] do
        centre = {r, 0, 0}

        u =
          if kind == "body_limb" do
            {-1, 0, 0}
          else
            {:ok, u, _} = Moon.disc(scene.moon, @t, centre)
            u
          end

        {:ok, q} = Orbital.Attitude.Alignment.from_direction(u, {0, 0, 1})
        phase = phase(Quaternion.multiply(q, Quaternion.increment({offset, 0, 0})), w, a)
        s = rule(scene, kind, if(kind == "body_limb", do: 0, else: 10), 150)
        {ranges, decision} = Clearance.sweep([{@t, @t + 5, centre, 20.0}], phase, @t, s, 0.25)

        failures =
          for i <- 0..500, t = @t + i / 100, reduce: [] do
            acc ->
              state =
                StateVector.new!(
                  {r, (i - 250) * 0.08, 0},
                  {0, 8, 0},
                  Epoch.new!(t, :tdb),
                  scene.frame
                )

              point =
                Pointing.new!(scene.frame, Motion.kinematics_at_phase(phase, @t, t).quaternion)

              {:ok, result} = Angular.evaluate(state, point, %{}, s)

              if Result.status(result) == "supported" do
                acc
              else
                refute Enum.any?(ranges, fn {a, b} -> a <= t and t <= b end)
                [t | acc]
              end
          end

        case decision do
          :supported ->
            assert failures == []

          {:violated, bounds} ->
            assert Enum.any?(
                     failures,
                     &(&1 >= bounds["starts_at_s"] and &1 <= bounds["ends_at_s"])
                   )

          :sampled ->
            :ok
        end

        {kind, decision}
      end

    for kind <- ["body_limb", "moon_limb"] do
      assert {kind, :supported} in outcomes
      assert Enum.any?(outcomes, &match?({^kind, {:violated, _}}, &1))
    end
  end

  test "exact or marginal tangency is sampled and missing cells never imply full coverage", %{
    scene: scene
  } do
    c = {7000, 0, 0}
    alpha = :math.asin(scene.body.equatorial_radius_km / 7000)

    {:ok, q} =
      Orbital.Attitude.Alignment.from_direction(
        {-:math.cos(alpha), :math.sin(alpha), 0},
        {0, 0, 1}
      )

    p = phase(q, 0, 0)

    for threshold <- [-1.0e-9, 0, 1.0e-9] do
      s = rule(scene, "body_limb", threshold, 180)
      assert {[], :sampled} = Clearance.sweep([{@t, @t + 5, c, 0}], p, @t, s, 0.25)
    end

    s = rule(scene, "body_limb", -1, 180)

    assert {[_, _], :sampled} =
             Clearance.sweep([{@t, @t + 2, c, 0}, {@t + 3, @t + 5, c, 0}], p, @t, s, 0.25)

    for invalid <- [
          phase(q, 1, -1),
          Map.put(p, "angular_velocity_inertial_deg_s", [1, 0, 0])
          |> Map.put("angular_acceleration_inertial_deg_s2", [0, 1, 0])
        ] do
      assert {[], :sampled} = Clearance.sweep([{@t, @t + 5, c, 0}], invalid, @t, s, 0.25)
    end
  end

  test "near-surface balls round outwards even at a nearly vertical tangent" do
    for radius <- [1737.4, 6378.137] do
      c = {radius + 1 + 1.0e-10, 0, 0}
      assert {u, spread, {lo, hi}} = Clearance.disc(c, 1.0, radius)
      assert Vector3.norm(u) > 0.999999
      assert spread > 0 and lo < hi
      assert hi >= :math.asin(radius / (elem(c, 0) - 1))
      assert :unknown == Clearance.disc({radius + 1, 0, 0}, 1, radius)
    end
  end

  @seed {816, 4242, 708}
  @span 0.4
  test "seeded three-dimensional observer motion across grazing envelopes", %{scene: scene} do
    :rand.seed(:exsss, @seed)

    for kind <- ["body_limb", "moon_limb"] do
      decisions =
        for i <- 1..1200 do
          {centre, d, u} = observer_ball(scene, kind, i)
          {phase, side} = random_sweep(u, i)
          session = rule(scene, kind, -180, 180)

          # Keep the attitude clock local. At modern absolute epochs two
          # adjacent floats can straddle a very narrow high-rate crossing.
          sample = fn elapsed ->
            t = @t + elapsed
            p = observer(centre, d, u, side, elapsed / @span)
            state = StateVector.new!(p, {0, 0, 0}, Epoch.new!(t, :tdb), scene.frame)
            point = Pointing.new!(scene.frame, Motion.phase_at(phase, elapsed).quaternion)
            {:ok, r} = Angular.evaluate(state, point, %{}, session)
            r.metrics["angle_deg"]
          end

          samples =
            for tick <- 0..40, t = @t + tick / 100 do
              {_, elapsed} = Motion.phase_clock(phase, @t, t)
              {t, sample.(elapsed)}
            end

          minimum = Enum.min_by(samples, &elem(&1, 1)) |> elem(1)

          offset =
            Enum.at(
              [0.0, 1.0e-9, -1.0e-9, 1.0e-6, -1.0e-6, 1.0e-3, -1.0e-3, 10.0, -10.0],
              rem(i, 9)
            )

          low = min(180.0, minimum + offset)
          cell = {@t, @t + @span, centre, d}
          {ranges, decision} = Clearance.sweep([cell], phase, @t, %{session | low: low}, 0.05)
          diagnostic = "seed #{inspect(@seed)}, #{kind}, case #{i}, threshold #{low}"

          for {t, x} <- samples, x < low do
            refute Enum.any?(ranges, fn {a, b} -> a <= t and t <= b end), diagnostic
          end

          case decision do
            :supported ->
              assert minimum >= low, diagnostic
              :supported

            {:violated, bounds} ->
              a = bounds["starts_at_s"]
              b = bounds["ends_at_s"]
              # The 10 ms grid can miss an attained minimum. Locate the lowest
              # millisecond neighbourhood and refine it with scalar queries.
              assert Enum.any?(samples, fn {t, x} -> t >= a and t <= b and x < low end) or
                       witness?(sample, a - @t, if(b == @t + @span, do: @span, else: b - @t), low),
                     diagnostic

              :violated

            :sampled ->
              :sampled
          end
        end

      assert Enum.sort(Enum.uniq(decisions)) == [:sampled, :supported, :violated]
    end
  end

  defp observer_ball(scene, kind, i) do
    {:ok, m, reach} = Moon.enclosure(scene.moon, @t, @t + @span)
    radial = unit_vector()
    d = if rem(i, 5) == 0, do: 0.0, else: 300 * :rand.uniform()
    gap = :math.pow(10, 7 * :rand.uniform() - 6)

    c =
      cond do
        rem(i, 3) != 0 -> Vector3.scale(radial, 6800 + 35364 * :rand.uniform())
        kind == "moon_limb" -> Vector3.add(m, Vector3.scale(radial, 1737.4 + reach + d + gap))
        true -> Vector3.scale(radial, scene.body.equatorial_radius_km + d + gap)
      end

    v = if kind == "body_limb", do: Vector3.scale(c, -1), else: Vector3.subtract(m, c)
    {c, d, Vector3.scale(v, 1 / Vector3.norm(v))}
  end

  defp unit_vector do
    w = {:rand.normal(), :rand.normal(), :rand.normal()}
    Vector3.scale(w, 1 / Vector3.norm(w))
  end

  defp random_sweep(u, i) do
    spin = unit_vector()
    {:ok, q} = Orbital.Attitude.Alignment.from_direction(u, spin)
    offset = Enum.at([1.0e-9, 180 - 1.0e-9, :rand.uniform(), 180 * :rand.uniform()], rem(i, 4))
    q = Quaternion.multiply(q, Quaternion.increment({offset, 0, 0}))
    w = 500 * :rand.uniform()
    a = (500 * :rand.uniform() - w) / @span

    phase = %{
      phase(q, 0, 0)
      | "ends_after_s" => @span,
        "angular_velocity_inertial_deg_s" => Tuple.to_list(Vector3.scale(spin, w)),
        "angular_acceleration_inertial_deg_s2" => Tuple.to_list(Vector3.scale(spin, a))
    }

    side = Vector3.cross(u, spin)
    {phase, Vector3.scale(side, 1 / Vector3.norm(side))}
  end

  # Visit both radial extremes and swing the transverse component around
  # the full sphere while varying its distance from the centre.
  defp observer(c, d, u, side, f) do
    phi = 2 * :math.pi() * f
    gamma = 7 * phi

    transverse =
      Vector3.add(
        Vector3.scale(side, :math.cos(gamma)),
        Vector3.scale(Vector3.cross(u, side), :math.sin(gamma))
      )

    ray = Vector3.add(Vector3.scale(u, :math.cos(phi)), Vector3.scale(transverse, :math.sin(phi)))
    Vector3.add(c, Vector3.scale(ray, d * (0.75 + 0.25 * :math.cos(6 * phi))))
  end

  defp witness?(sample, a, b, low) do
    grid = for i <- 0..ceil((b - a) * 1000), t = min(b, a + i / 1000), do: {sample.(t), t}
    {angle, t} = Enum.min(grid)

    {left, right} =
      Enum.reduce(1..32, {max(a, t - 0.001), min(b, t + 0.001)}, fn _, {x, y} ->
        h = (y - x) / 3
        if sample.(x + h) < sample.(y - h), do: {x, y - h}, else: {x + h, y}
      end)

    min(angle, sample.((left + right) / 2)) < low
  end
end
