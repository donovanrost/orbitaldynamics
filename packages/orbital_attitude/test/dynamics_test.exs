defmodule Orbital.Attitude.DynamicsTest do
  use ExUnit.Case, async: true
  alias Orbital.Attitude.{Aem, Dynamics, Profile}
  alias Orbital.Attitude.Dynamics.{Model, Result}
  alias Orbital.Attitude.Motion.Inertia
  alias Orbital.Foundation.{Frame, Epoch, Quaternion, Vector3}
  @deg 180 / :math.pi()
  @frame Frame.earth_inertial_j2000()
  @identity {1, 0, 0, 0}
  @zero {0, 0, 0}
  defp initial(w, q \\ @identity),
    do: %{
      epoch: Epoch.new!(0, :utc),
      frame: @frame,
      quaternion: q,
      angular_velocity_deg_s: Vector3.scale(w, @deg)
    }

  defp model(moments, opts \\ []),
    do: Model.new!([inertia_tensor_kg_m2: Inertia.diagonal(moments)] ++ opts)

  defp close(x, y, tol), do: assert(Vector3.norm(Vector3.subtract(x, y)) < tol)

  defp invariants(r) do
    a = Result.at(r, 0)
    assert r.summary.max_momentum_residual_nms < 1.0e-8 * Vector3.norm(a.momentum_inertial_nms)
    assert r.summary.integrator.max_norm_defect < 1.0e-10

    for i <- 0..(r.count - 1)//31 do
      b = Result.at(r, i)
      assert_in_delta b.locked_energy_j / a.locked_energy_j, 1, 1.0e-8
    end

    for <<_::float-native, a::float-native, b::float-native, c::float-native, d::float-native,
          _::binary-size(24) <- hd(r.profile.segments).spans>> do
      assert_in_delta a * a + b * b + c * c + d * d, 1, 8.0e-16
    end
  end

  test "one day of symmetric-top coning, body nutation and dense attitude" do
    w = {0.002, 0, 0.007}
    h = {0.004, 0, 0.021}
    lambda = 0.0035

    {:ok, r} =
      Dynamics.propagate(model([2, 2, 3]), initial(w),
        duration_s: 86400,
        step_s: 10,
        rtol: 1.0e-12,
        atol_q: 1.0e-14,
        atol_rate: 1.0e-15
      )

    invariants(r)

    for i <- 0..8640//80 do
      t = i * 10
      row = Result.at(r, i)

      close(
        row.body_rate_rad_s,
        {0.002 * :math.cos(lambda * t), 0.002 * :math.sin(lambda * t), 0.007},
        1.0e-11
      )

      q =
        Quaternion.multiply(
          Quaternion.increment(Vector3.scale(h, t * @deg / 2)),
          Quaternion.increment({0, 0, -lambda * t * @deg})
        )

      {:ok, node} = Profile.evaluate(r.profile, %{}, t)
      assert Quaternion.distance_deg(q, node.quaternion) / @deg < 1.0e-7
    end
  end

  test "CCSDS 504.0-B-2 Annex F5.4 published spin and nutation after 300 seconds" do
    k = 0.01 * :math.cos(10 / @deg)
    q = Quaternion.from_euler("ZXZ", {90, 10, 45})

    w =
      Vector3.add(
        Quaternion.rotate(q, {0, 0, 1}),
        {0.01 * :math.cos(70 / @deg), 0, 0.01 * :math.sin(70 / @deg)}
      )

    {:ok, r} =
      Dynamics.propagate(model([1, 1, k / (1 + k)]), initial(Vector3.scale(w, 1 / @deg), q),
        duration_s: 300
      )

    {:ok, first} = Profile.evaluate(r.profile, %{}, 0)
    published_pose(first.quaternion, [0.3812, 0.0805, 0.0334, 0.9204], [0.1736, 0, 0.9848])
    h = Result.at(r, 0).momentum_inertial_nms
    published_components(Vector3.scale(h, 1 / Vector3.norm(h)), [0.3420, 0, 0.9397])

    published_pose(r.final_state.quaternion, [0.7747, 0.0584, 0.0650, 0.6263], [
      0.1739,
      -0.0091,
      0.9847
    ])
  end

  defp published_pose(q, expected, axis) do
    sign = if elem(q, 0) < 0, do: -1, else: 1
    published_components(q, Enum.map(expected, &(&1 * sign)))
    published_components(Quaternion.rotate(q, {0, 0, 1}), axis)
  end

  defp published_components(values, expected) do
    for {actual, want} <- Enum.zip(Tuple.to_list(values), expected),
        do: assert_in_delta(actual, want, 5.0e-5)
  end

  # For J=(2,3,4), initial (a,0,c), use m=a²/(2c²), u=ct/√3.
  # Below m=1 the solution is (a cn, 2a sn/√3, c dn). Above it use
  # 1/m, u=at/√6 and (a dn, √(8/3)c sn, c cn). Values tabulated with
  # 50-digit elliptic functions, period 4K divided by the argument rate.
  test "both triaxial families and repeated intermediate-axis flips near the separatrix" do
    for {a, c, period, at123, at_end} <- [
          {0.01, 0.02, 562.4546412353877,
           {0.0018926354964570184, 0.01133830856742168, 0.018756093264889268},
           {-0.007500563745232507, -0.007636887979074872, 0.019445545203160237}},
          {0.03, 0.01, 545.7477389305624,
           {0.026536609977245815, 0.01615790130413138, 0.00144769974173897},
           {0.026985804599055984, 0.015133466231791001, -0.00375723634194278}},
          {0.01414, 0.01, 3768.368429779224,
           {0.011196082728684977, 0.009972450820966193, 0.007918733120504756},
           {0.005621619105257672, -0.014981633139076302, 0.003978881838192614}}
        ] do
      {:ok, r} =
        Dynamics.propagate(model([2, 3, 4]), initial({a, 0, c}),
          duration_s: 86400,
          step_s: 3,
          rtol: 1.0e-12,
          atol_q: 1.0e-14,
          atol_rate: 1.0e-15
        )

      invariants(r)
      close(Result.at(r, 41).body_rate_rad_s, at123, 1.0e-12)
      close(Result.at(r, r.count - 1).body_rate_rad_s, at_end, 1.0e-8)

      times =
        for i <- 1..(r.count - 1),
            x = elem(Result.at(r, i - 1).body_rate_rad_s, 1),
            y = elem(Result.at(r, i).body_rate_rad_s, 1),
            x < 0 and y >= 0,
            do: 3 * (i - 1 - x / (y - x))

      assert length(times) == floor(86400 / period)
      assert_in_delta List.last(times) / length(times), period, 1.0e-5
    end
  end

  test "off-axis basis leaves the inertial motion unchanged and AEM preserves all nodes" do
    q = Quaternion.increment({0, 0, 45})
    j = Model.new!(inertia_tensor_kg_m2: [[2.5, 0.5, 0], [0.5, 2.5, 0], [0, 0, 4]])
    w = {0.01, 0.02, 0.03}
    {:ok, a} = Dynamics.propagate(model([2, 3, 4]), initial(w), duration_s: 100.25)
    {:ok, b} = Dynamics.propagate(j, initial(w, q), duration_s: 100.25)

    assert Quaternion.distance_deg(
             Quaternion.multiply(a.final_state.quaternion, q),
             b.final_state.quaternion
           ) < 1.0e-7

    {:ok, bytes} =
      Aem.export(b.profile, %{},
        step_s: 1,
        object_id: "2000-001A",
        object_name: "TEST",
        originator: "TEST",
        creation_date: "2000-01-01T12:00:00"
      )

    {:ok, p} = Aem.decode(bytes)

    for t <- Profile.sample_epochs(hd(b.profile.segments)) do
      {:ok, x} = Profile.evaluate(p, %{}, t)
      {:ok, y} = Profile.evaluate(b.profile, %{}, t)
      assert Quaternion.distance_deg(x.quaternion, y.quaternion) < 1.0e-10
      close(x.angular_velocity_deg_s, y.angular_velocity_deg_s, 1.0e-10)
    end
  end

  test "rated, speed and momentum clipping, zero crossing, braking and reversal" do
    wheel = [
      axis: {1, 0, 0},
      max_torque_nm: 0.04,
      capacity_nms: 0.2,
      max_speed_rad_s: 200 * :math.pi(),
      torque_speed: [{0, 0.04}, {100 * :math.pi(), 0.04}, {200 * :math.pi(), 0.02}]
    ]

    m = model([2, 3, 4], wheels: [wheel])
    {:ok, r} = Dynamics.propagate(m, initial(@zero), duration_s: 10, wheel_command: [0.1])
    assert r.summary.max_momentum_residual_nms < 1.0e-14
    assert_in_delta elem(Result.at(r, 1).body_rate_rad_s, 0), -0.02, 1.0e-14
    assert_in_delta hd(Result.at(r, 3).applied_wheel_nm), 0.0288, 1.0e-14
    assert r.final_state.wheel_momentum_nms == [0.2]
    [stats] = r.summary.wheels
    assert stats.torque == {10, 10.0}
    assert elem(stats.envelope, 0) > 0 and elem(stats.momentum, 0) > 0
    {:ok, b} = Dynamics.propagate(m, r.final_state, duration_s: 1, wheel_command: [-0.04])
    assert Result.at(b, 0).applied_wheel_nm == [-0.04]
    assert b.summary.max_momentum_residual_nms < 1.0e-14

    {:ok, c} =
      Dynamics.propagate(m, Map.put(initial(@zero), :wheel_momentum_nms, [-0.01]),
        duration_s: 5,
        step_s: 5,
        tick_s: 5,
        wheel_command: [0.04]
      )

    assert_in_delta hd(Result.at(c, 0).applied_wheel_nm), 0.022, 1.0e-14
    assert_in_delta hd(Result.at(c, 1).wheel_speed_rad_s), 100 * :math.pi(), 1.0e-10
  end

  test "bias impulse, passive stored momentum and final partial control interval" do
    wheel = [axis: {1, 0, 0}, max_torque_nm: 1, capacity_nms: 1]
    m = model([2, 3, 4], wheels: [wheel], bias_nm: {0.01, 0, 0})
    i = Map.put(initial(@zero), :wheel_momentum_nms, [0.3])
    {:ok, r} = Dynamics.propagate(m, i, duration_s: 2.25, step_s: 2, wheel_command: [0.1])
    assert Profile.sample_epochs(hd(r.profile.segments)) == [0, 2, 2.25]
    assert_in_delta hd(r.final_state.wheel_momentum_nms), 0.525, 1.0e-15
    close(Result.at(r, 2).impulse_inertial_nms, {0.0225, 0, 0}, 1.0e-14)
    assert r.summary.max_momentum_residual_nms < 1.0e-14
    i = %{i | angular_velocity_deg_s: {0, 1, 0}}
    {:ok, r} = Dynamics.propagate(model([2, 3, 4], wheels: [wheel]), i, duration_s: 10)
    assert r.final_state.wheel_momentum_nms == [0.3]
    assert elem(Result.at(r, 1).body_rate_rad_s, 2) > 0
    assert r.summary.max_momentum_residual_nms < 1.0e-10
  end

  test "half-turn tie is sign independent and the final reference is sampled with diagnostics off" do
    wheels =
      for a <- [{1, 0, 0}, {0, 1, 0}, {0, 0, 1}], do: [axis: a, capacity_nms: 1, max_torque_nm: 1]

    m = model([2, 3, 4], wheels: wheels)

    jobs =
      for sign <- [-1, 1] do
        p = Profile.new!(@frame, :utc, [Profile.hold(0, 2.5, {0, sign, 0, 0})])
        {m, initial(@zero), [duration_s: 2.5, step_s: 2, settle_s: 2, tracking: [profile: p]]}
      end

    [{:ok, a}, {:ok, b}] = Enum.to_list(Dynamics.propagate_many(jobs))
    assert a.history == <<>> and a.count == 3
    assert a.final_state == b.final_state
    assert a.summary.error_samples == 2
    assert a.summary.max_error_deg < 180
  end

  test "reject unphysical inertia, unresolved spin, unstable gains and exhausted step budget" do
    assert_raise ArgumentError, fn -> model([1, 1, 3]) end
    m = model([2, 3, 4])

    assert {:error, :ambiguous_attitude_interval} =
             Dynamics.propagate(m, initial({4, 0, 0}), duration_s: 1)

    assert {:error, :step_limit} =
             Dynamics.propagate(m, initial({1, 0, 0}), duration_s: 10, max_steps: 1)

    wheels =
      for a <- [{1, 0, 0}, {0, 1, 0}, {0, 0, 1}], do: [axis: a, capacity_nms: 1, max_torque_nm: 1]

    assert_raise ArgumentError, ~r/ZOH/, fn ->
      Dynamics.propagate(model([2, 3, 4], wheels: wheels), initial(@zero),
        duration_s: 1,
        tracking: [omega_n: 1.0]
      )
    end
  end

  defp near_singular_model do
    # The Frobenius condition of A Aᵀ is about 9.24e9 (limit 1e10).
    wheels =
      for axis <- [{1, 0, 0}, {0, 1, 0}, {1, 0, 2.2e-5}],
          do: [axis: axis, capacity_nms: 1, max_torque_nm: 1]

    model([2, 3, 4], wheels: wheels)
  end

  test "tracking accepts prepared rows near the condition limit and checks reference norms" do
    m = near_singular_model()
    hold = Profile.hold(0, 1, {1, 0, 0, 1.0e-6})

    run = fn segment ->
      profile = Profile.new!(@frame, :utc, [segment])
      Dynamics.propagate(m, initial(@zero), duration_s: 1, tracking: [profile: profile])
    end

    assert {:ok, r} = run.(hold)
    assert r.count == 2
    assert Enum.any?(Result.at(r, 0).applied_wheel_nm, &(&1 != 0))
    assert {:error, :invalid_input} = run.(%{hold | quaternion: {2, 0, 0, 0}})
  end

  test "active control rejects a subnormal nominal period" do
    t = 1.0e-310

    assert {:error, :invalid_input} =
             Dynamics.propagate(near_singular_model(), initial(@zero),
               duration_s: t,
               step_s: t,
               tick_s: t,
               wheel_command: [0, 0, 0]
             )
  end

  test "finite body command whose allocation overflows fails even without history" do
    # Inject a large finite spatial acceleration into the packed guidance.
    # Jzz times acceleration is representable, its near-singular allocation is not.
    row = <<1.0::float-native, 0::size(512), 1.0e305::float-native>>
    zeros = [0.0, 0.0, 0.0]

    for diagnostics <- [false, true] do
      settings = %{
        epoch: 0.0,
        duration_s: 1.0,
        step_s: 1.0,
        tick_s: 1.0,
        tape_step_s: 30.0,
        ticks: 1,
        outputs: 2,
        stride: 1,
        diagnostics: diagnostics,
        settle_s: 0.0,
        max_steps: 100,
        max_step_s: 1.0,
        min_step_s: 1.0e-9,
        rtol: 1.0e-10,
        atol_q: 1.0e-12,
        atol_rate: 1.0e-13,
        atol_impulse: 1.0e-12,
        wn: 0.2,
        zeta: 1.0,
        command: zeros
      }

      assert {:error, :numerical_range} =
               Orbital.Attitude.Native.integrate(
                 near_singular_model(),
                 settings,
                 [1.0 | zeros ++ zeros],
                 zeros,
                 <<>>,
                 row <> row
               )
    end
  end
end
