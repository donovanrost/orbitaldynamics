defmodule Orbital.Attitude.AccelerationTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.Environment.{CachedEnvironment, FixedEnvironment, SourceBoundProvider}
  alias Orbital.Astro.SphericalScene
  alias Orbital.Attitude.{Law, Profile}
  alias Orbital.Foundation.{CentralBody, Epoch, Frame, Quaternion, StateVector, SurfaceSite}
  alias Orbital.Foundation.Vector3, as: V

  @frame Frame.earth_inertial_j2000()
  @deg 180 / :math.pi()
  @roll {:inertial, {0.3, 0.7, 0.4}}
  @caps [orbit: :jerk, targets: :acceleration, environment: :accelerations]

  # A circular in-plane component plus an independent vertical oscillation.
  defp row(t) do
    f = t * 0.001
    g = t * 0.003
    r = {7000 * :math.cos(f), 7000 * :math.sin(f), 500 * :math.sin(g)}
    v = {-7 * :math.sin(f), 7 * :math.cos(f), 1.5 * :math.cos(g)}
    second = fn {x, y, z} -> {-1.0e-6 * x, -1.0e-6 * y, -9.0e-6 * z} end
    state = StateVector.new!(r, v, Epoch.new!(t, :utc), @frame)
    u = {0.6 * :math.cos(g), 0.6 * :math.sin(g), 0.8}

    env = %{
      sun_direction: u,
      sun_direction_rate: {-0.0018 * :math.sin(g), 0.0018 * :math.cos(g), 0},
      sun_direction_acceleration: {-5.4e-6 * :math.cos(g), -5.4e-6 * :math.sin(g), 0}
    }

    dt = t - 100

    target = %{
      state
      | position_km: V.add(r, {20, 10 + dt, 5 + 0.001 * dt * dt}),
        velocity_km_s: V.add(v, {0, 1, 0.002 * dt})
    }

    %{
      state: state,
      acceleration: second.(r),
      jerk: second.(v),
      environment: env,
      targets: %{other: target},
      target_accelerations: %{other: V.add(second.(r), {0, 0, 0.002})}
    }
  end

  defp pose(law, t, source) do
    input = source.(t)
    {:ok, k} = Law.resolve(law, input.state, input)
    k
  end

  defp richardson(coarse, fine), do: V.scale(V.subtract(V.scale(fine, 4), coarse), 1 / 3)
  defp error(x, y), do: V.norm(V.subtract(x, y))

  defp check(law, source, t, floor \\ 1.0e-13) do
    assert law.order == 2
    k = pose(law, t, source)
    a = k.angular_acceleration_deg_s2
    w = fn dt -> pose(law, t + dt, source).angular_velocity_deg_s end
    fd = for h <- [2, 1, 0.5, 0.25, 0.125], do: V.scale(V.subtract(w.(h), w.(-h)), 0.5 / h)
    estimate = richardson(Enum.at(fd, -2), List.last(fd))
    tol = max(floor, 3.0e-9 * max(V.norm(a), V.norm(k.angular_velocity_deg_s) ** 2 / @deg))
    assert error(a, estimate) < tol
    k
  end

  test "smooth spatial accelerations agree with rate differences and mounted rotation increments" do
    for {primary, secondary} <- [
          {:nadir, :velocity},
          {:nadir, :orbit_normal},
          {:sun, :orbit_normal},
          {:nadir, :sun},
          {:nadir, @roll},
          {:sun, @roll},
          {{:body, :other}, @roll},
          {{:spacecraft, :other}, @roll}
        ] do
      law = Law.track(primary, secondary, source: @caps, mount: Quaternion.increment({13, 21, 5}))
      k = check(law, &row/1, 100)
      if is_tuple(primary), do: assert(V.norm(k.angular_acceleration_deg_s2) > 0.01)

      if secondary == :velocity do
        q = fn dt -> pose(law, 100 + dt, &row/1).quaternion end

        fd = fn h ->
          V.scale(
            V.subtract(Quaternion.delta(q.(0), q.(h)), Quaternion.delta(q.(-h), q.(0))),
            1 / (h * h)
          )
        end

        assert error(k.angular_acceleration_deg_s2, richardson(fd.(1), fd.(0.5))) < 1.0e-11
      end
    end

    check(Law.inertial({1, 0, 0, 0}), &row/1, 100)
  end

  test "inclined eccentric Kepler frame has fixed normal and conserved angular momentum" do
    mu = 398_600.4418
    semi_major = 7800
    eccentricity = 0.1
    n = :math.sqrt(mu / semi_major ** 3)
    tilt = fn x, y -> {x, 0.8 * y, 0.6 * y} end
    b = semi_major * :math.sqrt(1 - eccentricity ** 2)

    source = fn t ->
      mean = n * t

      anomaly =
        Enum.reduce(1..5, mean, fn _, u ->
          u - (u - eccentricity * :math.sin(u) - mean) / (1 - eccentricity * :math.cos(u))
        end)

      c = :math.cos(anomaly)
      s = :math.sin(anomaly)
      speed = n / (1 - eccentricity * c)
      r = tilt.(semi_major * (c - eccentricity), b * s)
      v = tilt.(-semi_major * s * speed, b * c * speed)
      radius = V.norm(r)
      a = V.scale(r, -mu / radius ** 3)
      j = V.scale(V.subtract(v, V.scale(r, 3 * V.dot(r, v) / radius ** 2)), -mu / radius ** 3)
      %{state: StateVector.new!(r, v, Epoch.new!(t, :utc), @frame), acceleration: a, jerk: j}
    end

    k = check(Law.nadir(:none, source: @caps), source, 1000)
    %{state: %{position_km: r, velocity_km_s: v}} = source.(1000)
    expected = V.scale(V.cross(r, v), -2 * @deg * V.dot(r, v) / V.norm(r) ** 4)
    assert error(k.angular_acceleration_deg_s2, expected) < 1.0e-18
  end

  defp scene_source(provider, config) do
    scene = SphericalScene.new!(CentralBody.earth(), @frame, :utc, {provider, config})
    site = SurfaceSite.new!("station", 10, 25, minimum_elevation_deg: 0)
    ground = SphericalScene.site_constants(scene, site)
    fn t -> Map.merge(row(t), %{scene: scene, prepared_site: ground}) end
  end

  test "site and mirror include ground acceleration and normalized bisector derivatives" do
    fixed =
      FixedEnvironment.new!(@frame, Epoch.new!(0, :utc),
        sun_direction: {0, 1, 0},
        rotation_rate_rad_s: 0.0001,
        rotation_angle_rad: 0,
        starts_at_s: 0,
        ends_at_s: 200
      )

    {:ok, data} = SourceBoundProvider.load(SourceBoundProvider.checked_in_options())

    for {provider, config, t, floor} <- [
          {FixedEnvironment, fixed, 100, 1.0e-13},
          {CachedEnvironment, data, 820_497_700, 3.0e-11}
        ],
        primary <- [:site, {:bisector, :sun, :site}] do
      law = Law.track(primary, @roll, provider: provider, source: [orbit: :acceleration])
      check(law, scene_source(provider, config), t, floor)
    end
  end

  test "Sun acceleration uses the outgoing chord except at the final knot" do
    {:ok, data} = SourceBoundProvider.load(SourceBoundProvider.checked_in_options())
    source = scene_source(CachedEnvironment, data)
    law = Law.sun_track(@roll, provider: CachedEnvironment)

    for sample <- tl(data.samples) do
      t = sample.seconds_since_j2000
      h = if sample == List.last(data.samples), do: -4, else: 4
      w = fn dt -> pose(law, t + dt, source).angular_velocity_deg_s end
      diff = fn d -> V.scale(V.subtract(w.(d), w.(0)), 1 / d) end
      a = V.subtract(V.scale(diff.(h / 2), 2), diff.(h))
      assert error(pose(law, t, source).angular_acceleration_deg_s2, a) < 1.0e-18
    end
  end

  test "order follows only required capabilities and promised derivatives are checked" do
    assert Law.nadir().order == 0
    assert Law.nadir(:none, source: [orbit: :acceleration]).order == 1
    assert Law.target_track({:body, :other}, @roll, source: [orbit: :jerk]).order == 1
    assert Law.sun_track(@roll, source: [environment: :rates]).order == 1
    assert_raise ArgumentError, fn -> Law.nadir(:none, source: [orbit: :unknown]) end
    law = Law.nadir(:none, source: @caps)
    input = row(0)

    assert {:unknown, :missing_direction_acceleration} =
             Law.resolve(law, input.state, Map.delete(input, :jerk))

    assert {:unknown, :roll_reference_singular} =
             Law.resolve(Law.nadir({:inertial, {1, 0, 0}}, source: @caps), input.state, input)

    p = Profile.new!(@frame, :utc, [Profile.law(0, 5, law, :orbit)])

    source = fn ts ->
      send(self(), {:epochs, ts})
      {:ok, Enum.map(ts, &row/1)}
    end

    assert {:ok, [a, a, _]} = Profile.reference_many(p, %{orbit: source}, [0, 0, 5])
    assert_received {:epochs, [0, 0, 5]}
    refute_received {:epochs, _}
    assert_raise ArgumentError, fn -> Profile.reference_many(p, %{orbit: source}, [1, 0]) end

    assert_raise ArgumentError, fn ->
      Profile.reference(p, %{orbit: fn _ -> {:ok, [row(2)]} end}, 1)
    end

    assert {:unknown, :incomplete_geometry} =
             Profile.reference(p, %{orbit: fn _ -> {:ok, []} end}, 1)
  end

  test "roll acceleration agrees with differentiating the projected spin quotient" do
    # Orthogonal great circles at different rates, away from a roll singularity.
    z = {0.6, 0.8, 0}
    dz = {-0.008, 0.006, 0}
    ddz = V.scale(z, -0.0001)
    r = {0, 0.8, 0.6}
    dr = {0, -0.012, 0.016}
    ddr = V.scale(r, -0.0004)

    env = %{
      sun_direction: z,
      sun_direction_rate: dz,
      sun_direction_acceleration: ddz,
      target: r,
      target_rate: dr,
      target_acceleration: ddr
    }

    {:ok, k} =
      Law.resolve(Law.track(:sun, :site, source: @caps), row(0).state, %{environment: env})

    {:ok, x, y, c, s} = Orbital.Attitude.Alignment.axes(z, r)
    w = V.scale(k.angular_velocity_deg_s, 1 / @deg)
    dy = V.cross(w, y)
    dc = V.dot(dz, r) + V.dot(z, dr)
    ds = V.dot(x, dr) - c * V.dot(x, dz)

    derivative =
      V.dot(dy, dr) + V.dot(y, ddr) - dc * V.dot(y, dz) - c * (V.dot(dy, dz) + V.dot(y, ddz))

    assert_in_delta V.dot(k.angular_acceleration_deg_s2, z),
                    @deg * (derivative - ds * V.dot(w, z)) / s,
                    1.0e-15
  end

  test "rate-only sources share the central stencil and keep the center pose" do
    for law <- [
          Law.nadir(:none, source: [orbit: :acceleration]),
          Law.sun_track(@roll, source: [environment: :rates]),
          Law.target_track({:spacecraft, :other}, @roll)
        ] do
      profile = Profile.new!(@frame, :utc, [Profile.law(0, 200, law, :orbit, 0.125)])

      source = fn ts ->
        assert ts == [99.875, 100, 100.125]
        {:ok, Enum.map(ts, &row/1)}
      end

      {:ok, k} = Profile.reference(profile, %{orbit: source}, 100)
      rate = fn t -> pose(law, t, &row/1).angular_velocity_deg_s end
      assert k.angular_velocity_deg_s === rate.(100)

      assert k.angular_acceleration_deg_s2 ===
               V.scale(V.subtract(rate.(100.125), rate.(99.875)), 4.0)
    end
  end

  test "native chunks preserve ordering, frames and unknown derivatives" do
    law = Law.nadir(:none, source: @caps)
    p = Profile.new!(@frame, :utc, [Profile.law(0, 300, law, :orbit)])
    ts = Enum.to_list(0..256)
    source = fn times -> {:ok, Enum.map(times, &row/1)} end
    assert {:ok, rows} = Profile.reference_many(p, %{orbit: source}, ts)
    assert rows === Enum.map(ts, &pose(law, &1, fn t -> row(t) end))
    missing = fn _ -> {:ok, [Map.delete(row(0), :jerk)]} end

    assert {:unknown, :missing_direction_acceleration} =
             Profile.reference(p, %{orbit: missing}, 0)

    mismatch = fn _ ->
      {:ok, [put_in(row(0), [:state, Access.key(:frame)], Frame.moon_icrf())]}
    end

    assert_raise ArgumentError, fn -> Profile.reference(p, %{orbit: mismatch}, 0) end
  end

  test "supplied pointing retains its five-epoch acceleration stencil" do
    p = Profile.new!(@frame, :utc, [Profile.law(0, 10, Law.supplied(), :pose, 0.5)])

    source = fn ts ->
      assert ts == [4.0, 4.5, 5, 5.5, 6.0]

      {:ok,
       for(
         t <- ts,
         do:
           Map.put(
             row(t),
             :pointing,
             Orbital.Foundation.Pointing.new!(@frame, Quaternion.increment({0, 0, t * t}))
           )
       )}
    end

    assert {:ok, k} = Profile.reference(p, %{pose: source}, 5)
    assert error(k.angular_acceleration_deg_s2, {0, 0, 2}) < 1.0e-12
  end
end
