defmodule Orbital.Attitude.Motion.Envelope do
  @moduledoc "Wheel speed and torque bounds for fixed-axis phases with stored angular momentum."
  alias Orbital.Attitude.Motion.{Agility, Momentum}
  alias Orbital.Foundation.Quaternion, as: Q
  alias Orbital.Foundation.Vector3, as: V
  @rad :math.pi() / 180
  @zero {0, 0, 0}

  def bind(m, p, dest) do
    gap = dest["epoch_s"] - p["epoch_s"]
    l = Momentum.source(m, p)
    h0 = check_endpoint(m, p, l)
    h1 = if m.hardware.disturbance == @zero, do: check_endpoint(m, dest, l)

    Map.merge(m, %{
      l: l,
      h0: h0,
      h1: h1,
      gap: gap,
      radius: V.norm(m.hardware.disturbance) * max(0, gap)
    })
  end

  defp check_endpoint(m, p, l) do
    h = Momentum.wheels(m, p, l)

    for {x, i} <- Enum.with_index(h),
        abs(x) > cap(m, i) + 1.0e-12,
        do: fail("endpoint_momentum_exceeds_capacity")

    h
  end

  defp fail(reason \\ "wheel_envelope_exceeded"), do: throw({:wheel_limit, reason})
  defp cap(m, i), do: elem(m.hardware.capacity, i) * (1 - m.momentum_headroom_fraction)
  defp motor(m, i), do: elem(m.hardware.motor, i) * (1 - m.torque_headroom_fraction)

  @doc false
  def directional?(%{l: l, hardware: hardware}), do: l == @zero and hardware.disturbance == @zero
  def directional?(_), do: true

  def phase(m, q, rotation, size, v, a, kind) do
    e = Q.rotate(Q.inverse(q), V.scale(rotation, 1 / size))

    if directional?(m) do
      directional_phase(m, e, size, kind, Agility.limits_for_axis(m, e, v, a))
    else
      item = request(kind, Q.rotate(Q.inverse(q), m.l), e, size, v, a)
      [result] = evaluate(m, [item])
      stored_phase(m, e, resolve(result))
    end
  end

  # Convert declared integers where they first enter floating arithmetic.
  # The native float decoder only accepts integers through signed 64 bits.
  @doc false
  def request(kind, h, e, size, v, a), do: {kind, h, e, size * 1.0, v * 1.0, a * 1.0}

  @doc false
  def hardware(m) do
    h = m.hardware

    {h.inertia, h.allocator, Tuple.to_list(h.capacity), Tuple.to_list(m.null),
     1 - m.momentum_headroom_fraction, m.radius}
  end

  def evaluate(m, items) do
    h = m.hardware
    hardware = hardware(m)

    if match?([_], items) and elem(h.allocator, 0) != :minimax and tuple_size(h.capacity) <= 8 do
      Orbital.Attitude.Native.envelope_single(hardware, m.motors, m.by_wheel, items)
    else
      Orbital.Attitude.Native.envelope_limits(hardware, m.motors, m.by_wheel, items)
    end
  end

  @doc false
  def resolve(:arithmetic_error), do: raise(ArithmeticError)
  def resolve(reason) when is_atom(reason), do: fail(Atom.to_string(reason))
  def resolve(result), do: result

  @doc false
  def stored_phase(m, e, {rate, acc, vb, ab, margins}) do
    rate_binding =
      case vb do
        0 -> "declared_rate_cap"
        :minimax -> "momentum_facet"
        i when is_integer(i) -> elem(Enum.at(m.caps, i - 1), 3)
        label -> label
      end

    phase_evidence(e, rate, acc, rate_binding, ab, margins)
  end

  @doc false
  def directional_phase(m, e, size, kind, {rate, acc, vb, ab}) do
    peak = if kind == :slew, do: min(rate, :math.sqrt(size * acc)), else: size
    rows = Orbital.Attitude.Motion.Allocation.select(m.regions, e)

    margins =
      for {r, i} <- Enum.with_index(rows) do
        c = V.dot(r, e) * @rad
        b = elem(m.null, i)
        {cap(m, i) - max(abs(b), abs(b - c * peak)), motor(m, i) - abs(c) * acc}
      end

    phase_evidence(e, rate, acc, vb, ab, margins)
  end

  defp phase_evidence(e, rate, acc, vb, ab, margins) do
    {rate, acc,
     %{
       "axis_body" => Tuple.to_list(e),
       "rate_limit_deg_s" => rate,
       "acceleration_limit_deg_s2" => acc,
       "rate_binding" => vb,
       "acceleration_binding" => ab,
       "margins" => margins
     }}
  end

  # Saved phases are commands, not new sizing decisions. Diagnose their
  # envelope without changing or rejecting them. Resource replay checks the
  # actual sampled path even when the conservative box extends past a cap.
  def fixed(model, plan, l) do
    m =
      Map.merge(model, %{l: l, radius: V.norm(model.hardware.disturbance) * plan["available_s"]})

    phases =
      for p <- plan["phases"] do
        dt = p["ends_after_s"] - p["starts_after_s"]
        q = Q.new!(p["quaternion_wxyz"])
        w = List.to_tuple(p["angular_velocity_inertial_deg_s"])
        a = List.to_tuple(p["angular_acceleration_inertial_deg_s2"])
        last = V.add(w, V.scale(a, dt))
        v = max(V.norm(w), V.norm(last))
        axis = if V.norm(w) > V.norm(last), do: w, else: last
        e = if v > 0, do: Q.rotate(Q.inverse(q), V.scale(axis, 1 / v)), else: {1, 0, 0}
        h = Q.rotate(Q.inverse(q), l)
        angle = (V.norm(w) + V.norm(last)) * dt / 2
        accel = V.norm(a)

        {%{"kind" => p["kind"], "peak_rate_deg_s" => v, "acceleration_deg_s2" => accel},
         {:fixed, h, e, angle, v, accel}}
      end

    {commands, items} = Enum.unzip(phases)
    ms = Enum.map(evaluate(m, items), &elem(resolve(&1), 4))

    Map.merge(minimum_margins(ms), %{
      "fixed_commands" => commands,
      "gap_impulse_bound_nms" => m.radius
    })
  end

  defp minimum_margins(ms) do
    {h, u} =
      Enum.zip_with(ms, fn rows ->
        {Enum.min(for {h, _} <- rows, do: h), Enum.min(for {_, u} <- rows, do: u)}
      end)
      |> Enum.unzip()

    %{"momentum_margin_nms" => h, "torque_margin_nm" => u}
  end

  def evidence(m, phases, nominal, q) do
    active = for p <- phases, p != :null, do: p["margins"]

    margins =
      if active == [] do
        # During a pure hold, external impulse is known exactly. Convexity
        # puts the maximum absolute projection at one of the endpoints.
        point = %{
          "quaternion_wxyz" => Tuple.to_list(q),
          "angular_velocity_inertial_deg_s" => [0, 0, 0]
        }

        start = Momentum.wheels(m, point, m.l)

        last =
          Momentum.wheels(
            m,
            point,
            V.add(m.l, V.scale(Q.rotate(q, m.hardware.disturbance), m.gap))
          )

        peaks = Enum.zip_with(start, last, fn a, b -> max(abs(a), abs(b)) end)

        peaks =
          case m.hardware.allocator do
            {:minimax, _} ->
              caps = Tuple.to_list(m.hardware.capacity)
              fraction = Enum.max(Enum.zip_with(peaks, caps, &(&1 / &2)))
              Enum.map(caps, &(&1 * fraction))

            _ ->
              peaks
          end

        [
          for {x, i} <- Enum.with_index(peaks) do
            remaining = Enum.min(for {_, u} <- Enum.at(m.by_wheel, i), do: u)
            if x > cap(m, i) + 1.0e-12, do: fail("endpoint_momentum_exceeds_capacity")
            if remaining < -1.0e-12, do: fail()
            {cap(m, i) - x, remaining}
          end
        ]
      else
        active
      end

    [brake | rest] =
      Enum.map(phases, fn p -> if p == :null, do: p, else: Map.delete(p, "margins") end)

    {ramp, legs} = List.pop_at(rest, -1)

    {key, slew} =
      case legs do
        [leg] ->
          {"slew", leg}

        _ ->
          {"slew_legs",
           Enum.zip_with(legs, Enum.slice(phases, 1, length(legs)), fn leg, raw ->
             if leg == :null, do: leg, else: Map.merge(leg, minimum_margins([raw["margins"]]))
           end)}
      end

    %{
      "brake" => brake,
      key => slew,
      "ramp_to_tracking" => ramp,
      "momentum_headroom_fraction" => m.momentum_headroom_fraction,
      "torque_headroom_fraction" => m.torque_headroom_fraction,
      "gap_impulse_bound_nms" => m.radius,
      "zero_momentum_required_s" => nominal
    }
    |> Map.merge(minimum_margins(margins))
  end
end
