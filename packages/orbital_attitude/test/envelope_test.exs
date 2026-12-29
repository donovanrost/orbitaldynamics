defmodule Orbital.Attitude.EnvelopeTest do
  use ExUnit.Case, async: true
  alias Orbital.Attitude.{AgilityCases, EnvelopeCases, Motion}
  alias Motion.{Envelope, RigidBody}
  alias Orbital.Foundation.Vector3, as: V
  @q {1.0, 0.0, 0.0, 0.0}
  @bias {0, 0, 1.0e-5}

  defp digest(terms) do
    Base.encode16(:crypto.hash(:sha256, :erlang.term_to_binary(terms, [:deterministic])))
  end

  defp phases(law) do
    for d <- [{0, 0, 0}, @bias],
        l <- [{0, 0, 0.04}, {0.04, 0, 0}, {0.02, 0.03, -0.01}],
        sign <- [-1, 1],
        kind <- [:slew, :brake, :ramp] do
      m = Map.merge(EnvelopeCases.model(law, d), %{l: l, radius: V.norm(d) * 150})
      n = if kind == :slew, do: 125.0, else: 0.7
      Envelope.phase(m, @q, {0, 0, sign * n}, n, 8, 3, kind)
    end
  end

  defp plans(law) do
    m = EnvelopeCases.model(law, @bias)
    {p, q, l} = AgilityCases.scenario(m, 150)

    rigid =
      RigidBody.new!(%{
        inertia_tensor_kg_m2: Motion.Inertia.list(m.hardware.inertia),
        max_body_torque_nm: {1, 1, 1}
      })

    {:ok, plan} = Motion.transition(p, q, Map.put(l, :rigid_body, rigid))

    direct =
      Motion.transition(
        %{p | "angular_velocity_inertial_deg_s" => [0.1, 0, 0]},
        %{q | "angular_velocity_inertial_deg_s" => [0, 0.2, 0]},
        Map.delete(l, :keep_out)
      )

    [plan, direct, Envelope.fixed(m, plan, {0.2, 0.1, 0.3}), AgilityCases.plan(m, 30)]
  end

  test "matched standalone triad, signed storage, disturbance and refusals" do
    m = Map.put(EnvelopeCases.model(:triad, @bias), :radius, V.norm(@bias) * 150)

    assert [
             {v, a, 3, "motor_torque:3", ms},
             :wheel_envelope_exceeded,
             {reverse, _, 3, "motor_torque:3", _},
             :endpoint_rate_exceeds_limit
           ] =
             EnvelopeCases.standalone(m)

    rad = :math.pi() / 180
    assert_in_delta v * rad, (0.18 + 0.04 - m.radius) / 4, 1.0e-15
    assert_in_delta reverse * rad, (0.18 - 0.04 - m.radius) / 4, 1.0e-15
    assert_in_delta a * rad, (0.08 - 1.0e-5 - m.radius * v * rad) / 4, 1.0e-15
    {h, u} = List.last(ms)
    assert abs(h) < 1.0e-15 and abs(u) < 1.0e-15
  end

  test "large declared integers enter floating arithmetic before native decoding" do
    m = Map.merge(EnvelopeCases.model(:triad, @bias), %{l: {0, 0, 0.04}, radius: 0.0015})
    large = Integer.pow(2, 80)
    solve = fn cap -> Envelope.phase(m, @q, {0, 0, 90}, 90, cap, 3, :slew) end
    assert solve.(large) === solve.(large * 1.0)
    assert_raise ArithmeticError, fn -> solve.(Integer.pow(2, 2000)) end
  end

  test "a triangular peak can bind the declared acceleration on both limits" do
    model = Map.put(EnvelopeCases.model(:triad, @bias), :radius, 0.0015)
    [result] = Envelope.evaluate(model, [{:slew, {0.04, 0, 0}, {1, 0, 0}, 1, 4, 1}])
    {_, _, evidence} = Envelope.stored_phase(model, {1, 0, 0}, result)
    assert evidence["rate_binding"] == "declared_accel_cap"
    assert evidence["acceleration_binding"] == "declared_accel_cap"
  end

  test "zero storage recovers directional duration or a conservative minimax bound" do
    for law <- [:triad, :pinv, :four, :minimax],
        axis <- [{1, 0, 0}, {0, -1, 0}, {0.6, 0, 0.8}],
        angle <- [1, 90] do
      m = Map.put(EnvelopeCases.model(law, {0, 0, 0}), :radius, 0.0)
      {v, a, _, _} = Motion.Agility.limits_for_axis(m, axis, 8, 3)
      [{rate, accel, _, _, _}] = Envelope.evaluate(m, [{:slew, {0, 0, 0}, axis, angle, 8, 3}])
      {peak, ta, tc} = Motion.slew_times(angle, v, a)
      {actual, t, c} = Motion.slew_times(angle, rate, accel)

      if law in [:triad, :pinv] do
        assert_in_delta peak, actual, 1.0e-14
        assert_in_delta 2 * ta + tc, 2 * t + c, 1.0e-13
      else
        assert 2 * t + c >= 2 * ta + tc - 1.0e-13
      end
    end
  end

  test "perpendicular storage projects onto transverse motors during a brake and short slew" do
    m = Map.put(EnvelopeCases.model(:triad, {0, 0, 0}), :radius, 0.0)
    h = {0.04, 0, 0}
    z = {0, 0, 1}
    rad = :math.pi() / 180

    # Rotating about Z gives H = 0.04 (cos θ, -sin θ, 0).
    # The slew covers 30 degrees. Brake sizing uses full-circle gyro
    # bounds, then the actual stopping arc for momentum.
    for {kind, size, theta, gx} <- [
          {:brake, 1, rad * rad / (2 * 0.02), 0.04},
          {:slew, 30, :math.pi() / 6, 0.02}
        ] do
      [{rate, accel, 3, "motor_torque:3", [{hx, ux}, {hy, uy}, {hz, uz}]}] =
        Envelope.evaluate(m, [{kind, h, z, size, 8, 3}])

      speed = if kind == :brake, do: rad, else: 0.18 / 4
      assert_in_delta rate * rad, 0.18 / 4, 1.0e-15
      assert_in_delta accel * rad, 0.08 / 4, 1.0e-15
      assert_in_delta hx, 0.18 - 0.04, 1.0e-15
      assert_in_delta hy, 0.18 - 0.04 * :math.sin(theta), 1.0e-15
      assert_in_delta hz, 0.18 - 4 * speed, 1.0e-15
      assert_in_delta ux, 0.08 - gx * speed, 1.0e-15
      assert_in_delta uy, 0.08 - 0.04 * speed, 1.0e-15
      assert_in_delta uz, 0, 1.0e-15
    end
  end

  @tag skip:
         :os.type() != {:unix, :darwin} or
           not String.starts_with?(
             to_string(:erlang.system_info(:system_architecture)),
             "aarch64"
           )
  test "complete pre-migration phase, plan, fixed diagnostic and refusal terms" do
    for {law, phase_hash, plan_hash} <- [
          {:triad, "A6C64DDF804145ED45F7D560EECF43B8CD35F5541EFCD676E4B9378213041355",
           "4492C57CA2506CFEFFA07B5832C464C631305FD4EDF6D8E724381D5A2111ACB6"},
          {:pinv, "85F67A65CC46D1D6F838E0AFA987BDEB0CD65E29F46905074D90ED3100F1742F",
           "CE40C1F62DA737EBD8B869DD9B0489C8E0E8A1598D8721B2C850EADC4CFD5DDD"},
          {:four, "89F1DD6C212A82120E4773F606889121E855912E8C08A087F9A42208F41E917C",
           "09F508E0ABAC3DB4EEF8B82B7BD8F9850F268D62A954825C7C559FDF0DCCD1BC"},
          {:minimax, "52C0E947B81A1D276BABFC40675D340896BF83A91F3D80F4FC7AA7B9EF42E8AB",
           "82BC8B27534EB5B5CC8AF7F87888B610B60B439EBF02F8C5713B5ACED4216C9B"}
        ] do
      assert digest(phases(law)) == phase_hash
      assert digest(plans(law)) == plan_hash
    end

    # Separate scalar sine and cosine differ from a contracted call on this arc.
    q = {-0.27484959705800993, -0.33906501439274084, 0.5514130205058665, -0.710940430576639}
    r = {34.70065864303452, -21.211124039563803, 16.30984812484437}
    l = {0.05998061034912519, -0.004303075097652409, -0.12432870299605811}
    m = Map.merge(EnvelopeCases.model(:pinv, {0, 0, 0}), %{l: l, radius: 0.0})
    {_, _, evidence} = Envelope.phase(m, q, r, 43.81847371985539, 6, 3, :slew)
    assert {_, 0.03965408707799303} = List.last(evidence["margins"])

    h = EnvelopeCases.model(:triad, @bias).hardware
    mixed = Motion.Agility.new(%{h | initial: {0.14, -0.06, 0.16}})
    # Ten wheel-refused routes. The first winning leg binds wheel two.
    assert digest(AgilityCases.plan(mixed, 150)) ==
             "CEE5673252236A66B44BB4FDFBB66394F5B4255748B020D657C54C5D3F4742F3"
  end
end
