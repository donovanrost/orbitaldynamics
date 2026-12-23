defmodule Orbital.Attitude.ProfileTest do
  use ExUnit.Case, async: true
  alias Orbital.Attitude.{Aem, Law, Motion, Profile}
  alias Orbital.Foundation.{Epoch, Frame, Quaternion, StateVector}
  alias Orbital.Foundation.Vector3, as: V
  @frame Frame.earth_inertial_j2000()
  @n 0.001
  @degrees 180 / :math.pi()
  defp circular(t) do
    c = :math.cos(t * @n)
    s = :math.sin(t * @n)
    r = {7000 * c, 7000 * s, 0}
    state = StateVector.new!(r, {-7 * s, 7 * c, 0}, Epoch.new!(t, :utc), @frame)
    %{state: state, acceleration: V.scale(r, -@n * @n)}
  end

  defp source(ts), do: {:ok, Enum.map(ts, &circular/1)}
  defp close(x, y, tol \\ 1.0e-10), do: assert(V.norm(V.subtract(x, y)) < tol)

  test "ordered and overlapping derivative stencils agree with independent queries" do
    for opts <- [[], [source: [orbit: :acceleration]]],
        times <- [[1, 2, 3], [1.0, 1.125, 1.125, 1.25]] do
      law = Law.nadir(:none, opts)
      p = Profile.new!(@frame, :utc, [Profile.law(0, 4, law, :orbit, 0.125)])

      expected =
        Enum.map(times, fn t ->
          {:ok, row} = Profile.reference(p, %{orbit: &source/1}, t)
          row
        end)

      batch = fn ts ->
        assert ts == Enum.sort(Enum.uniq(ts))
        source(ts)
      end

      assert {:ok, ^expected} = Profile.reference_many(p, %{orbit: batch}, times)
    end
  end

  test "LVLH spatial rate, finite differences, coverage and batched source" do
    for opts <- [[], [source: [orbit: :acceleration]]] do
      p = Profile.new!(@frame, :utc, [Profile.law(0, 100, Law.nadir(:none, opts), :orbit, 0.1)])
      s = %{orbit: &source/1}
      assert {:ok, [a, b]} = Profile.evaluate_many(p, s, [0, 100])
      close(Quaternion.rotate(a.quaternion, {0, 0, 1}), {-1, 0, 0})
      close(Quaternion.rotate(a.quaternion, {1, 0, 0}), {0, 1, 0})
      close(b.angular_velocity_deg_s, {0, 0, @n * @degrees})
      assert {:ok, row} = Profile.reference(p, s, 50)
      close(row.angular_acceleration_deg_s2, {0, 0, 0})
      assert {:unknown, :outside_profile} = Profile.evaluate(p, s, 101)
    end
  end

  test "relative targets require the same center, frame and epoch" do
    %{state: state} = circular(0)

    for kind <- [:spacecraft, :body] do
      law = Law.target_track({kind, "target"}, {:inertial, {1, 0, 0}})
      target = %{state | position_km: {7000, 3, 4}}
      assert {:ok, k} = Law.resolve(law, state, %{targets: %{"target" => target}})
      close(Quaternion.rotate(k.quaternion, {0, 0, 1}), {0, 0.6, 0.8})

      assert {:unknown, :incompatible_target} =
               Law.resolve(law, state, %{
                 targets: %{"target" => %{target | frame: Frame.moon_icrf()}}
               })
    end
  end

  test "Sun yaw preserves radial nadir and follows the projected Sun near noon" do
    %{state: state} = circular(0)
    law = Law.nadir(:sun, source: [environment: :rates])

    resolve = fn beta ->
      Law.resolve(law, state, %{
        environment: %{sun_direction: {1, 0, beta}, sun_direction_rate: {0, 0, 0}}
      })
    end

    assert {:unknown, :roll_reference_singular} = resolve.(0)
    assert {:ok, k} = resolve.(1.0e-5)
    close(Quaternion.rotate(k.quaternion, {1, 0, 0}), {0, 0, 1})
    assert V.norm(k.angular_velocity_deg_s) > 5000

    assert {:infeasible, %{"reason" => "endpoint_rate_exceeds_limit"}} =
             Motion.transition(
               point(0, k.quaternion, k.angular_velocity_deg_s),
               point(10, k.quaternion, {0, 0, 0}),
               limits()
             )
  end

  defp limits, do: %{max_rate_deg_s: 5, max_accel_deg_s2: 2, settling_s: 1}

  defp point(t, q, w),
    do: %{
      "epoch_s" => t,
      "quaternion_wxyz" => Tuple.to_list(q),
      "angular_velocity_inertial_deg_s" => Tuple.to_list(w)
    }

  test "bounded slew joins moving endpoints on local phase clocks" do
    for t <- [0, 820_497_600.125], angle <- [0, 1.0e-7, 90] do
      q = Quaternion.increment({0, 0, angle})
      w = {0.1, 0.2, 0}

      assert {:ok, plan} =
               Motion.transition(point(t, {1, 0, 0, 0}, w), point(t + 60, q, w), limits())

      for [a, b] <- Enum.chunk_every(plan["phases"], 2, 1, :discard) do
        left = Motion.phase_at(a, a["ends_after_s"] - a["starts_after_s"])
        right = Motion.phase_at(b, 0)
        assert Quaternion.distance_deg(left.quaternion, right.quaternion) < 1.0e-9
        close(left.angular_velocity_deg_s, right.angular_velocity_deg_s, 1.0e-9)
      end

      for i <- 0..600 do
        k = Motion.at_epoch(plan, t + i / 10)
        assert V.norm(k.angular_velocity_deg_s) <= 5.000000001
        assert V.norm(k.angular_acceleration_deg_s2) <= 2.000000001
      end
    end
  end

  test "ADM F2.2 positive Z, hemisphere changes, and nonzero Hermite rates" do
    q = Quaternion.increment({0, 0, 90})
    r = Quaternion.increment({0, 0, 91}) |> Tuple.to_list() |> Enum.map(&(-&1)) |> List.to_tuple()
    p = Profile.new!(@frame, :utc, [Profile.sampled([{0, q, {0, 0, 1}}, {1, r, {0, 0, 1}}])])

    opts = [
      step_s: 0.5,
      object_id: "1999-001A",
      object_name: "EXCHANGE",
      originator: "TEST",
      creation_date: "2000-001T12:00:00"
    ]

    assert {:ok, bytes} = Aem.export(p, %{}, opts)
    assert {:ok, msg} = Orbital.Ccsds.Aem.decode(bytes)
    assert {:ok, ^bytes} = Orbital.Ccsds.Aem.encode(msg)
    {_, _, _, z, w, _, _, _} = hd(hd(msg.segments).samples)
    assert_in_delta z, :math.sqrt(0.5), 1.0e-14
    assert_in_delta w, z, 1.0e-14
    assert {:ok, imported} = Aem.decode(bytes)
    [block] = msg.segments
    [first | rest] = block.samples
    bad = %{block | samples: [put_elem(first, 7, 500.0) | rest]}
    assert {:ok, undersampled} = Orbital.Ccsds.Aem.encode(%{msg | segments: [bad]})
    assert {:error, :ambiguous_attitude_interval} = Aem.decode(undersampled)

    for t <- [0, 0.25, 0.5, 0.75, 1] do
      assert {:ok, k} = Profile.evaluate(imported, %{}, t)
      assert Quaternion.distance_deg(k.quaternion, Quaternion.increment({0, 0, 90 + t})) < 1.0e-9
      close(k.angular_velocity_deg_s, {0, 0, 1}, 1.0e-9)
    end

    assert_raise ArgumentError, fn ->
      Profile.sampled([{0, q, {0, 0, 180}}, {1, r, {0, 0, 1}}])
    end
  end

  test "motion exchange splits at phase boundaries and preserves spatial rates" do
    q = Quaternion.increment({30, 0, 0})
    w = {0, 0.5, 0}
    dest = Quaternion.multiply(Quaternion.increment({0, 0, 40}), q)
    {:ok, plan} = Motion.transition(point(0, q, w), point(60, dest, w), limits())
    p = Profile.new!(@frame, :utc, [Profile.motion(plan)])

    opts = [
      step_s: 0.5,
      object_id: "1999-001A",
      object_name: "EXCHANGE",
      originator: "TEST",
      creation_date: "2000-001T12:00:00"
    ]

    assert {:ok, bytes} = Aem.export(p, %{}, opts)
    assert {:ok, imported} = Aem.decode(bytes)

    assert length(imported.segments) ==
             Enum.count(plan["phases"], &(&1["ends_after_s"] > &1["starts_after_s"]))

    for s <- imported.segments, t <- [s.start, s.stop] do
      {:ok, a} = Profile.evaluate(p, %{}, t)
      {:ok, b} = Profile.evaluate(imported, %{}, t)
      assert Quaternion.distance_deg(a.quaternion, b.quaternion) < 1.0e-8
      close(a.angular_velocity_deg_s, b.angular_velocity_deg_s, 1.0e-8)
    end
  end

  test "nominal Sun yaw on both orbital arcs agrees with the circular orbit yaw angle" do
    law = Law.nadir(:sun, source: [environment: :rates])

    for beta <- [-0.5, 0.25], mu <- [-2.7, -1.2, 0.3, 2.9] do
      sun = {-:math.cos(beta), 0, :math.sin(beta)}
      %{state: state} = circular(mu / @n)

      {:ok, k} =
        Law.resolve(law, state, %{
          environment: %{sun_direction: sun, sun_direction_rate: {0, 0, 0}}
        })

      yaw = :math.atan2(-:math.tan(beta), :math.sin(mu))

      expected =
        {-:math.sin(mu) * :math.cos(yaw), :math.cos(mu) * :math.cos(yaw), -:math.sin(yaw)}

      close(Quaternion.rotate(k.quaternion, {1, 0, 0}), expected)
    end
  end

  test "a rotating site and constrained Sun pointing agree with independent axes" do
    alias Orbital.Astro.{Environment.FixedEnvironment, SphericalScene, Topocentric}
    alias Orbital.Foundation.{CentralBody, SurfaceSite}
    site = SurfaceSite.new!("observatory", 13.0, 37.0, minimum_elevation_deg: 0)
    earth = CentralBody.earth()

    env =
      FixedEnvironment.new!(@frame, Epoch.new!(0, :utc),
        sun_direction: {0, 1, 0},
        rotation_rate_rad_s: 0.0001,
        rotation_angle_rad: 0,
        starts_at_s: 0,
        ends_at_s: 200
      )

    scene = SphericalScene.new!(earth, @frame, :utc, {FixedEnvironment, env})
    src = %{scene: scene, prepared_site: SphericalScene.site_constants(scene, site)}
    %{state: state} = circular(100)
    law = Law.target_track(:site, {:inertial, {0, 0, 1}}, provider: FixedEnvironment)
    {:ok, k} = Law.resolve(law, state, src)
    check_rate(law, fn _ -> src end)

    ground =
      Quaternion.rotate(
        Quaternion.increment({0, 0, 0.01 * @degrees}),
        Topocentric.prepare(site, earth).origin
      )

    assert Orbital.Attitude.Alignment.error_deg(
             k.quaternion,
             {0, 0, 1},
             V.subtract(ground, state.position_km)
           ) < 1.0e-9

    sun = Law.sun_track({:inertial, {1, 0, 0}}, provider: FixedEnvironment)
    {:ok, s} = Law.resolve(sun, state, src)
    close(Quaternion.rotate(s.quaternion, {0, 0, 1}), {0, 1, 0})
    close(Quaternion.rotate(s.quaternion, {1, 0, 0}), {1, 0, 0})
    close(s.angular_velocity_deg_s, {0, 0, 0})
  end

  defp check_rate(law, geometry) do
    sample = fn t ->
      {:ok, k} = Law.resolve(law, circular(t).state, geometry.(t))
      k
    end

    fd = fn h ->
      Quaternion.delta(sample.(100 - h).quaternion, sample.(100 + h).quaternion)
      |> V.scale(0.5 / h)
    end

    extrapolated = V.scale(V.subtract(V.scale(fd.(0.05), 4), fd.(0.1)), 1 / 3)
    close(sample.(100).angular_velocity_deg_s, extrapolated, 1.0e-9)
  end

  test "analytic spatial rates agree with extrapolated rotations for nonuniform tracking" do
    geometry = fn t ->
      f = 0.003 * t
      g = 0.002 * t

      %{
        environment: %{
          sun_direction: {0.6 * :math.cos(f), 0.6 * :math.sin(f), 0.8},
          sun_direction_rate: {-0.0018 * :math.sin(f), 0.0018 * :math.cos(f), 0},
          target: {:math.cos(g), 0, :math.sin(g)},
          target_rate: {-0.002 * :math.sin(g), 0, 0.002 * :math.cos(g)}
        }
      }
    end

    roll = {:inertial, {0.3, 0.7, 0.4}}

    for law <- [
          Law.nadir(roll),
          Law.nadir(:sun, source: [environment: :rates]),
          Law.sun_track(roll, source: [environment: :rates]),
          Law.target_track({:bisector, :sun, :site}, roll, source: [environment: :rates])
        ] do
      check_rate(law, geometry)
    end
  end

  test "discontinuous sources are never silently extrapolated through a law boundary" do
    p =
      Profile.new!(@frame, :utc, [
        Profile.hold(0, 2, {1, 0, 0, 0}),
        Profile.law(2, 5, Law.nadir(), :orbit, 0.5)
      ])

    src = %{orbit: fn ts -> if hd(ts) < 2, do: {:unknown, :outside_source}, else: source(ts) end}
    assert {:ok, _} = Profile.evaluate(p, src, 1.99)
    assert {:unknown, :outside_source} = Profile.evaluate(p, src, 2)
    assert {:ok, _} = Profile.evaluate(p, src, 5)
    assert_raise ArgumentError, fn -> Profile.evaluate_many(p, src, [4, 3]) end
  end
end
