defmodule Orbital.Attitude.Motion.Envelope do
  @moduledoc "Wheel speed and torque bounds for fixed-axis phases with stored angular momentum."
  alias Orbital.Attitude.Motion.{Agility, Inertia, Momentum}
  alias Orbital.Foundation.Quaternion, as: Q
  alias Orbital.Foundation.Vector3, as: V
  @rad :math.pi() / 180
  @zero {0, 0, 0}
  @circle 2 * :math.pi()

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
      {rate, acc, vb, ab, margins} =
        solve(m, Q.rotate(Q.inverse(q), m.l), e, size * @rad, v * @rad, a * @rad, kind)

      phase_evidence(e, rate, acc, vb, ab, margins)
    end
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

  defp solve(m, h, e, size, v, a, kind) do
    j = Inertia.mul(m.hardware.inertia, e)
    parallel = V.scale(e, V.dot(e, h))
    arc = {parallel, V.subtract(h, parallel), V.cross(h, e)}
    angle = if kind == :slew, do: size, else: @circle
    lines = torques(m, j, arc, angle)

    {rate, acc, vb, ab, boxes} =
      if kind == :slew do
        boxes = boxes(m, j, arc, size)
        {limit, vb} = speed(boxes, v)
        {rate, acc, vb, ab} = optimum(lines, size, limit, a, vb)
        {rate, acc, vb, ab, boxes}
      else
        if size > v, do: fail("endpoint_rate_exceeds_limit")
        {acc, ab} = acceleration(lines, size, a)
        if acc <= 0, do: fail()
        angle = size * size / (2 * acc)
        arc = if kind == :ramp, do: put_elem(arc, 2, V.scale(elem(arc, 2), -1)), else: arc
        boxes = boxes(m, j, arc, angle, false)
        {limit, vb} = speed(boxes, v)
        if size > limit + 1.0e-14, do: fail()
        {limit, acc, vb, ab, boxes}
      end

    peak = if kind == :slew, do: min(rate, :math.sqrt(size * acc)), else: size
    margins = margins(m, boxes, lines, peak, acc)
    {rate / @rad, acc / @rad, vb, ab, margins}
  end

  # Projection of Rot(e,-theta) H is a + b cos(theta) + c sin(theta).
  defp extrema(b, c, angle) do
    radius = :math.sqrt(b * b + c * c)

    if angle >= @circle do
      {-radius, radius}
    else
      last = b * :math.cos(angle) + c * :math.sin(angle)
      t = :math.atan2(c, b)
      high = if t < 0, do: t + @circle, else: t
      low = t + :math.pi()

      {if(low <= angle or t == :math.pi(), do: -radius, else: min(b, last)),
       if(high <= angle, do: radius, else: max(b, last))}
    end
  end

  defp boxes(m, j, {p, b, c}, angle, rest \\ true) do
    rows =
      case m.hardware.allocator do
        {:minimax, fan} ->
          for {g, _} <- fan, do: {g, 0, 1 - m.momentum_headroom_fraction, "momentum_facet"}

        {_, rows} ->
          for {r, i} <- Enum.with_index(rows),
              do: {r, elem(m.null, i), cap(m, i), elem(Enum.at(m.caps, i), 3)}
      end

    for {r, bias, limit, name} <- rows do
      x = V.dot(r, b)
      y = V.dot(r, c)
      offset = bias + V.dot(r, p)
      {lo, hi} = extrema(x, y, angle)
      delta = V.norm(r) * m.radius

      if rest != :fixed and m.radius == 0 and
           max(
             if(rest, do: abs(offset + x), else: 0),
             abs(offset + x * :math.cos(angle) + y * :math.sin(angle))
           ) > limit + 1.0e-12,
         do: fail("endpoint_momentum_exceeds_capacity")

      {offset + lo - delta, offset + hi + delta, V.dot(r, j), limit, name}
    end
  end

  defp speed(boxes, v) do
    Enum.reduce(boxes, {v, "declared_rate_cap"}, fn {lo, hi, c, limit, name}, {best, _} = prev ->
      if lo < -limit - 1.0e-12 or hi > limit + 1.0e-12, do: fail()
      room = if c > 0, do: limit + lo, else: limit - hi
      if abs(c) * best > max(room, 0), do: {max(room, 0) / abs(c), name}, else: prev
    end)
  end

  defp torques(m, j, {_, b, c}, angle) do
    sin = :math.sin(angle)
    cos = :math.cos(angle)

    for {r, norm, u, name} <- m.motors do
      x = V.dot(r, c)
      y = -V.dot(r, b)
      # |cos| has period pi. On a shorter arc, a stationary point
      # occurs exactly when the endpoint derivative changes sign.
      gyro =
        if angle >= :math.pi() or y * (y * cos - x * sin) <= 0,
          do: :math.sqrt(x * x + y * y),
          else: max(abs(x), abs(x * cos + y * sin))

      {abs(V.dot(r, j)), gyro + norm * m.radius, u, name}
    end
  end

  defp margins(m, boxes, torques, v, a) do
    momentum =
      for {lo, hi, c, cap, _} <- boxes do
        cap - max(hi + max(-c * v, 0), -lo + max(c * v, 0))
      end

    momentum =
      case m.hardware.allocator do
        {:minimax, _} -> Enum.map(Tuple.to_list(m.hardware.capacity), &(&1 * Enum.min(momentum)))
        _ -> momentum
      end

    loads = List.to_tuple(for {c, g, _, _} <- torques, do: c * a + g * v)

    Enum.zip_with(momentum, m.by_wheel, fn h, rs ->
      {h, Enum.min(for {i, u} <- rs, do: u - elem(loads, i))}
    end)
  end

  defp acceleration(lines, v, a) do
    Enum.reduce(lines, {a, "declared_accel_cap"}, fn {c, g, u, name}, {best, _} = prev ->
      rem = u - g * v

      cond do
        c == 0 and rem < -1.0e-14 -> {-1.0, name}
        c > 0 and rem < c * best -> {rem / c, name}
        true -> prev
      end
    end)
  end

  # The upper boundary is the lower envelope of a = alpha - beta*v.
  # Each smooth piece has one stationary point. Include all corners and
  # the triangular boundary v^2 = angle*a, rationalized near zero.
  defp optimum(lines, angle, v, a, vb) do
    {limit, vb} =
      Enum.reduce(lines, {v, vb}, fn {c, g, u, name}, {best, _} = prev ->
        if c == 0 and g * best > u and g > 0, do: {u / g, name}, else: prev
      end)

    if limit <= 0, do: fail()

    {a0, _} = acceleration(lines, 0, a)
    if a0 <= 0, do: fail()

    edges = [
      {0.0, a, "declared_accel_cap"}
      | for({c, g, u, name} <- lines, c > 0, c * a0 + g * limit >= u, do: {g / c, u / c, name})
    ]

    # Sorted by increasing slope magnitude. Each edge joins the hull
    # once and can be removed once. Only active intersections matter.
    hull = edges |> Enum.sort() |> Enum.reduce([], &push/2)
    root = :math.sqrt(angle)

    candidates =
      for {beta, alpha, name, start} <- hull, alpha > 0, start <= limit, reduce: [{limit, vb}] do
        acc ->
          d = beta * root
          triangle = 2 * root * alpha / (:math.sqrt(d * d + 4 * alpha) + d)
          stationary = root * alpha / (:math.sqrt(alpha) + d)
          [{start, name}, {triangle, name}, {stationary, name} | acc]
      end

    best =
      Enum.reduce(candidates, nil, fn {speed, why}, best ->
        if speed > 0 and speed <= limit do
          {acc, ab} = acceleration(lines, speed, a)

          if acc > 0 do
            peak = min(speed, :math.sqrt(angle * acc))
            time = angle / peak + peak / acc
            if is_nil(best) or time < elem(best, 0), do: {time, speed, acc, why, ab}, else: best
          else
            best
          end
        else
          best
        end
      end)

    if is_nil(best), do: fail()
    {_, rate, acc, vb, ab} = best
    {rate, acc, vb, ab}
  end

  defp push({b, a, name}, []), do: [{b, a, name, 0.0}]
  defp push({b, _, _}, [{b, _, _, _} | _] = stack), do: stack

  defp push({b, a, name} = line, [{s, h, _, start} | tail] = stack) do
    x = (a - h) / (b - s)
    if x <= start, do: push(line, tail), else: [{b, a, name, x} | stack]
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
        parallel = V.scale(e, V.dot(h, e))
        arc = {parallel, V.subtract(h, parallel), V.cross(h, e)}
        theta = (V.norm(w) + V.norm(last)) * dt * @rad / 2
        j = Inertia.mul(model.hardware.inertia, e)
        boxes = boxes(m, j, arc, theta, :fixed)
        lines = torques(m, j, arc, theta)
        ms = margins(m, boxes, lines, v * @rad, V.norm(a) * @rad)
        {%{"kind" => p["kind"], "peak_rate_deg_s" => v, "acceleration_deg_s2" => V.norm(a)}, ms}
      end

    {commands, ms} = Enum.unzip(phases)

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
