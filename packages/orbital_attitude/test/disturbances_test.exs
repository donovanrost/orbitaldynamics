defmodule Orbital.Attitude.DisturbancesTest do
  use ExUnit.Case, async: true
  alias Orbital.Attitude.{Dynamics, Profile, Law}
  alias Orbital.Attitude.Dynamics.{Model, Result}
  alias Orbital.Foundation.{Frame, Epoch, StateVector, Spacecraft}
  alias Orbital.Foundation.Quaternion, as: Q
  alias Orbital.Foundation.Vector3, as: V

  alias Orbital.Astro.Environment.{
    AnalyticSun,
    EphemerisTime,
    ExponentialAtmosphereProvider,
    Shadow
  }

  alias Orbital.Astro.{Trajectory.Provider, Scenario}
  @frame Frame.earth_inertial_j2000()
  @j [[3, 0, 0], [0, 4, 0], [0, 0, 2]]
  @n :math.sqrt(398_600.4418 / 7000 ** 3)
  @deg 180 / :math.pi()
  @zero {0, 0, 0}
  @plate %{
    area_m2: 2,
    normal_b: {1, 0, 0},
    cop_b_m: {0, 0, 1},
    cd: 2,
    rho_spec: 0.3,
    rho_diff: 0.15
  }
  @au 149_597_870.7

  defp initial(q \\ {1, 0, 0, 0}, w \\ @zero),
    do: %{frame: @frame, epoch: Epoch.new!(0, :utc), quaternion: q, angular_velocity_deg_s: w}

  defp state(t, r, v), do: StateVector.new!(r, v, Epoch.new!(t, :utc), @frame)

  defp circular(times) do
    {:ok,
     for t <- times do
       c = :math.cos(t * @n)
       s = :math.sin(t * @n)
       r = {7000 * c, 7000 * s, 0}

       %{
         state: state(t, r, {-7000 * @n * s, 7000 * @n * c, 0}),
         acceleration: V.scale(r, -@n * @n)
       }
     end}
  end

  defp lvlh(t),
    do:
      Q.multiply(
        Q.increment({0, 0, t * @n * @deg}),
        Q.from_axes({0, 1, 0}, {0, 0, -1}, {-1, 0, 0})
      )

  test "pitch and coupled roll-yaw libration match the small-angle frequencies" do
    m = Model.new!(inertia_tensor_kg_m2: @j, gravity_gradient: true)
    kr = 2 / 3
    ky = 1 / 2
    b = 1 + 3 * kr + kr * ky
    freq2 = (b + :math.sqrt(b * b - 16 * kr * ky)) / 2
    # Roll starts at its maximum. The eigenvector gives the initial yaw derivative.
    roll = 0.01
    yaw_dot = @n * roll * (4 * kr - freq2) / (1 - kr)

    for {index, offset, velocity, frequency} <- [
          {1, {0, roll, 0}, @zero, @n * :math.sqrt(3 / 4)},
          {0, {roll, 0, 0}, {0, 0, yaw_dot}, @n * :math.sqrt(freq2)}
        ] do
      q = Q.multiply(lvlh(0), Q.increment(offset))
      w = V.add({0, 0, @n * @deg}, Q.rotate(q, velocity))

      {:ok, r} =
        Dynamics.propagate(m, initial(q, w), duration_s: 86400, step_s: 20, orbit: &circular/1)

      angles =
        for t <- 0..86400//20 do
          {:ok, p} = Profile.evaluate(r.profile, %{}, t)
          elem(Q.rotation_vector(Q.multiply(Q.inverse(lvlh(t)), p.quaternion)), index)
        end

      crossings =
        for {[x, y], i} <- Enum.with_index(Enum.chunk_every(angles, 2, 1, :discard)),
            x > 0 and y <= 0,
            do: 20 * (i + x / (x - y))

      assert length(crossings) > 10
      period = (List.last(crossings) - hd(crossings)) / (length(crossings) - 1)
      assert_in_delta period * frequency / (2 * :math.pi()), 1, 1.0e-4
    end
  end

  test "a product of inertia gives secular wheel storage in nadir tracking" do
    wheels =
      for axis <- [{1, 0, 0}, {0, 1, 0}, {0, 0, 1}],
          do: [axis: axis, capacity_nms: 1, max_torque_nm: 0.1]

    m =
      Model.new!(
        inertia_tensor_kg_m2: [[3, 0, 0.1], [0, 4, 0], [0.1, 0, 2]],
        gravity_gradient: true,
        wheels: wheels
      )

    p =
      Profile.new!(@frame, :utc, [
        Profile.law(0, 3600, Law.nadir(:none, source: [orbit: :acceleration]), :orbit, 0.125)
      ])

    {:ok, r} =
      Dynamics.propagate(m, initial(lvlh(0), {0, 0, @n * @deg}),
        duration_s: 3600,
        orbit: &circular/1,
        tracking: [profile: p, sources: %{orbit: &circular/1}]
      )

    expected = 3 * @n * @n * 0.1
    assert_in_delta elem(Result.at(r, 0).gravity_gradient_nm, 1), expected, 1.0e-18
    assert_in_delta Enum.at(r.final_state.wheel_momentum_nms, 1), expected * 3600, 3.0e-8
    assert r.summary.max_error_deg < 0.001
    assert r.summary.max_momentum_residual_nms < 1.0e-12
  end

  defp sample(plates, ray, r \\ {7000, 0, 0}) do
    m = Model.new!(inertia_tensor_kg_m2: @j, drag: true, srp: true, plates: plates)

    source = fn times ->
      v = V.add({3, 4, 0}, V.cross({0, 0, 7.292115e-5}, r))

      {:ok,
       for(
         t <- times,
         do: %{
           state: state(t, V.add(r, V.scale(v, t)), v),
           sun_position_km: V.add(r, V.scale(ray, @au)),
           density_kg_m3: 1.0e-12
         }
       )}
    end

    {:ok, result} = Dynamics.propagate(m, initial(), duration_s: 1, orbit: source)
    Result.at(result, 0)
  end

  test "oblique plate and offset box forces, face rejection and zero lever arm" do
    ray = {0.6, 0.8, 0}
    p = 1361 / 299_792_458
    a = sample([@plate], ray)
    # v_rel = (3000,4000,0) m/s. With arm +Z, torque = (-Fy,Fx,0).
    assert V.norm(V.subtract(a.drag_nm, {24.0e-6, -18.0e-6, 0})) < 1.0e-17
    assert V.norm(V.subtract(a.srp_nm, {1.2 * 0.56 * p, -1.2 * 0.88 * p, 0})) < 1.0e-18
    b = sample([%{@plate | normal_b: {-1, 0, 0}}], ray)
    assert b.drag_nm == @zero and b.srp_nm == @zero

    box =
      for axis <- [{1, 0, 0}, {0, 1, 0}, {0, 0, 1}],
          sign <- [-1, 1],
          do: %{@plate | normal_b: V.scale(axis, sign)}

    c = sample(box, ray)
    assert V.norm(V.subtract(c.drag_nm, {56.0e-6, -42.0e-6, 0})) < 1.0e-17

    assert V.norm(
             V.subtract(
               c.srp_nm,
               {(1.2 * 0.56 + 1.6 * 1.14) * p, -(1.2 * 0.88 + 1.6 * 0.42) * p, 0}
             )
           ) < 1.0e-18

    zero = sample(Enum.map(box, &%{&1 | cop_b_m: @zero}), ray)
    assert zero.drag_nm == @zero and zero.srp_nm == @zero
  end

  test "uniform apparent solar disc at umbra and penumbra" do
    ray = {1, 0, 0}
    assert sample([@plate], ray, {-7000, 0, 0}).srp_nm == @zero
    r = {-7000, 6378.1363, 0}

    fraction =
      Shadow.visible_fraction(
        :math.asin(695_700 / @au),
        :math.asin(6378.1363 / V.norm(r)),
        :math.atan2(6378.1363, 7000)
      )

    assert fraction > 0.49 and fraction < 0.51

    assert_in_delta elem(sample([@plate], ray, r).srp_nm, 1) /
                      elem(sample([@plate], ray).srp_nm, 1),
                    fraction,
                    1.0e-12
  end

  test "J2 trajectory, analytic Sun and atmosphere cover a short last tape span" do
    scenario =
      Scenario.new!("orbit", Spacecraft.new!("bus", 10), state(0, {7000, 0, 0}, {0, 7.5, 0}),
        duration_s: 61,
        output_step_s: 30
      )

    states =
      Provider.prepare!(%{"kind" => "j2"}, %{scenario: scenario, step: 30}) |> Provider.states()

    source = fn times ->
      assert times == [0, 30, 60, 61]

      {:ok,
       for s <- states do
         t = Epoch.to_seconds(s.epoch)
         sun = AnalyticSun.position(%AnalyticSun{}, EphemerisTime.tdb(t, :utc))

         {:ok, d} =
           ExponentialAtmosphereProvider.fetch(:atmosphere_density,
             altitude_km: V.norm(s.position_km) - 6378.1363
           )

         %{state: s, sun_position_km: sun, density_kg_m3: d["density_kg_m3"]}
       end}
    end

    m =
      Model.new!(
        inertia_tensor_kg_m2: @j,
        drag: true,
        srp: true,
        plates: [%{@plate | normal_b: {0, 1, 0}}, @plate]
      )

    assert {:ok, r} = Dynamics.propagate(m, initial(), duration_s: 61, orbit: source)
    assert V.norm(Result.at(r, 61).drag_nm) > 0
    assert V.norm(Result.at(r, 61).srp_nm) > 0
  end

  test "orbit and surface validation" do
    m = Model.new!(inertia_tensor_kg_m2: @j, gravity_gradient: true)

    for bad <- [
          fn s -> %{s | frame: Frame.gcrf()} end,
          fn s -> %{s | epoch: Epoch.new!(0, :tai)} end,
          fn s -> %{s | epoch: Epoch.new!(1, :utc)} end
        ] do
      source = fn times ->
        {:ok, for(t <- times, do: %{state: bad.(state(t, {7000, 0, 0}, @zero))})}
      end

      assert {:error, :orbit_frame_or_epoch} =
               Dynamics.propagate(m, initial(), duration_s: 10, orbit: source)
    end

    assert {:error, :incomplete_orbit} =
             Dynamics.propagate(m, initial(), duration_s: 10, orbit: fn _ -> {:ok, []} end)

    for bad <- [%{@plate | rho_spec: 0.9}, %{@plate | normal_b: {2, 0, 0}}] do
      assert_raise ArgumentError, fn -> Model.new!(inertia_tensor_kg_m2: @j, plates: [bad]) end
    end
  end
end
