defmodule Orbital.Attitude.Motion do
  @moduledoc "Constructive rate/acceleration-bounded SO(3) transitions with explicit endpoint angular velocities."
  alias __MODULE__.{Envelope, Momentum}
  alias __MODULE__.KeepOut
  alias Orbital.Foundation.Vector3, as: V
  alias Orbital.Foundation.Quaternion, as: Q

  @doc false
  def route_endpoint(point, limits, side) do
    q = Q.new!(point["quaternion_wxyz"])

    w =
      Orbital.Foundation.Arguments.vector!(
        point["angular_velocity_inertial_deg_s"],
        "endpoint rate"
      )

    speed = V.norm(w)

    {v, a, _} =
      phase_limits(limits[:agility], q, w, speed, limits.max_rate_deg_s, limits.max_accel_deg_s2)

    if speed <= v do
      time = speed / a
      dt = if side == :brake, do: time, else: -time
      {Q.multiply(Q.increment(V.scale(w, dt / 2)), q), time}
    end
  end

  @doc false
  def route_arc?({from, brake}, {to, ramp}, gap, limits) do
    available = gap - brake - ramp - limits.settling_s
    vmax = limits.max_rate_deg_s
    amax = limits.max_accel_deg_s2

    if is_nil(limits[:agility]) and available >= 180 / vmax + vmax / amax do
      true
    else
      rotation = Q.delta(from, to)
      angle = V.norm(rotation)
      {v, a, _} = phase_limits(limits[:agility], from, rotation, angle, vmax, amax)
      {_, accelerate, cruise} = slew_times(angle, v, a)
      brake + 2 * accelerate + cruise + limits.settling_s + ramp <= gap
    end
  end

  @doc false
  def slew_times(angle, vmax, accel) do
    peak = min(vmax, :math.sqrt(angle * accel))
    cruise = if peak == 0, do: 0.0, else: max(0.0, (angle - peak * peak / accel) / peak)
    {peak, peak / accel, cruise}
  end

  def transition(source, destination, limits, hold_position \\ :before_slew) do
    transition_plan(source, destination, limits, hold_position)
  end

  defp transition_plan(source, destination, %{agility: model} = limits, position) do
    m = Envelope.bind(model, source, destination)
    plan = construct(source, destination, %{limits | agility: m}, position)
    Momentum.report(plan, source, destination, %{limits | agility: m})
  catch
    {:wheel_limit, reason} -> refusal(source, destination, reason)
  end

  defp transition_plan(source, destination, limits, position),
    do: construct(source, destination, limits, position)

  defp refusal(source, destination, reason),
    do:
      {:infeasible,
       %{
         "reason" => reason,
         "status" => "violated",
         "source_epoch_s" => source["epoch_s"],
         "destination_epoch_s" => destination["epoch_s"]
       }}

  defp construct(source, destination, %{keep_out: set} = limits, position) do
    plain = Map.delete(limits, :keep_out)

    with {:ok, plan} <- construct(source, destination, plain, position) do
      KeepOut.measure(set, :plan, fn ->
        retry = fn ->
          config = Map.drop(limits.wait_policy, ~w(park_quaternion_wxyz park_minimum_dwell_s))
          construct(source, destination, %{plain | wait_policy: config}, position)
        end

        KeepOut.Planner.run(plan, source, destination, limits, position, retry)
      end)
    end
  end

  defp construct(source, destination, limits, hold_position) do
    case limits[:wait_policy] do
      nil -> direct_transition(source, destination, limits, hold_position)
      policy -> __MODULE__.Wait.plan(source, destination, limits, hold_position, policy)
    end
  end

  @doc false
  def direct_transition(source, destination, %{agility: m} = limits, position)
      when not is_map_key(m, :l) do
    transition(source, destination, Map.delete(limits, :wait_policy), position)
  end

  def direct_transition(source, destination, limits, hold_position) do
    build(source, destination, limits, hold_position)
  catch
    {:wheel_limit, reason} -> refusal(source, destination, reason)
  end

  defp build(source, destination, limits, hold_position) do
    q0 = Q.new!(source["quaternion_wxyz"])
    q1 = Q.new!(destination["quaternion_wxyz"])

    w0 =
      Orbital.Foundation.Arguments.vector!(
        source["angular_velocity_inertial_deg_s"],
        "source angular velocity"
      )

    w1 =
      Orbital.Foundation.Arguments.vector!(
        destination["angular_velocity_inertial_deg_s"],
        "target angular velocity"
      )

    unless hold_position in [:before_slew, :terminal],
      do: raise(ArgumentError, "invalid transition hold position")

    if hold_position == :terminal and V.norm(w1) != 0,
      do: raise(ArgumentError, "terminal hold requires zero destination angular velocity")

    speed0 = V.norm(w0)
    speed1 = V.norm(w1)
    vmax = limits.max_rate_deg_s
    accel = limits.max_accel_deg_s2
    agility = limits[:agility]
    {v0, a0, brake_limits} = phase_limits(agility, q0, w0, speed0, vmax, accel, :brake)
    {v1, a1, ramp_limits} = phase_limits(agility, q1, w1, speed1, vmax, accel, :ramp)
    brake = speed0 / a0
    ramp = speed1 / a1
    stopped = Q.multiply(Q.increment(V.scale(w0, brake / 2)), q0)
    preramp = Q.multiply(Q.increment(V.scale(w1, -ramp / 2)), q1)
    rotation = Q.delta(stopped, preramp)
    angle = V.norm(rotation)

    {vmax, accel, slew_limits} =
      phase_limits(agility, stopped, rotation, angle, vmax, accel, :slew)

    {peak, accelerate, cruise} = slew_times(angle, vmax, accel)
    duration = brake + 2 * accelerate + cruise + limits.settling_s + ramp
    gap = destination["epoch_s"] - source["epoch_s"]

    evidence = %{
      "source_epoch_s" => source["epoch_s"],
      "destination_epoch_s" => destination["epoch_s"],
      "available_s" => gap,
      "required_s" => duration,
      "time_margin_s" => gap - duration,
      "brake_s" => brake,
      "slew_angle_deg" => angle,
      "slew_s" => 2 * accelerate + cruise,
      "settling_s" => limits.settling_s,
      "ramp_s" => ramp,
      "peak_rate_deg_s" => max(peak, max(speed0, speed1)),
      "max_accel_deg_s2" => accel
    }

    evidence =
      if agility do
        phases = [brake_limits, slew_limits, ramp_limits]

        nominal =
          if Map.has_key?(agility, :l) and (agility.l != {0, 0, 0} or agility.radius != 0) do
            {p, t} = nominal_endpoint(q0, w0, speed0, limits, 1)
            {r, u} = nominal_endpoint(q1, w1, speed1, limits, -1)
            d = Q.delta(p, r)
            n = V.norm(d)

            {v, a, _} =
              phase_limits(agility, p, d, n, limits.max_rate_deg_s, limits.max_accel_deg_s2)

            {_, ta, tc} = slew_times(n, v, a)
            t + 2 * ta + tc + limits.settling_s + u
          else
            duration
          end

        Map.put(evidence, "wheel_timing", Envelope.evidence(agility, phases, nominal, stopped))
      else
        evidence
      end

    cond do
      speed0 > v0 or speed1 > v1 ->
        {:infeasible, Map.merge(evidence, %{"reason" => "endpoint_rate_exceeds_limit"})}

      gap < duration ->
        {:infeasible, Map.merge(evidence, %{"reason" => "insufficient_transition_time"})}

      true ->
        axis = if angle > 0, do: V.scale(rotation, 1 / angle), else: {0.0, 0.0, 0.0}

        commands = [
          {brake, if(speed0 > 0, do: V.scale(w0, -a0 / speed0), else: {0.0, 0.0, 0.0}), "brake"},
          {gap - duration, {0.0, 0.0, 0.0}, "hold"},
          {accelerate, V.scale(axis, accel), "slew_accelerate"},
          {cruise, {0.0, 0.0, 0.0}, "slew_cruise"},
          {accelerate, V.scale(axis, -accel), "slew_decelerate"},
          {limits.settling_s, {0.0, 0.0, 0.0}, "settle"},
          {ramp, if(speed1 > 0, do: V.scale(w1, a1 / speed1), else: {0.0, 0.0, 0.0}),
           "ramp_to_tracking"}
        ]

        commands =
          if hold_position == :terminal do
            [brake, hold | rest] = commands
            [brake | rest] ++ [hold]
          else
            commands
          end

        {phases, {_, q, w}} =
          Enum.map_reduce(commands, {0.0, q0, w0}, fn {d, a, kind}, {t, q, w} ->
            residual = Q.distance_deg(q, q1)

            correction =
              if hold_position == :terminal and kind == "hold" and V.norm(w) == 0 and
                   residual <= 1.0e-12, do: residual, else: 0.0

            # Canonicalize an already reached terminal hold to its declared
            # target, not to identity. This preserves genuine tiny targets while
            # preventing floating roundoff from creating a later fictitious slew.
            q = if correction > 0, do: q1, else: q

            phase = %{
              "kind" => kind,
              "starts_after_s" => t,
              "ends_after_s" => t + d,
              "quaternion_wxyz" => Tuple.to_list(q),
              "angular_velocity_inertial_deg_s" => Tuple.to_list(w),
              "angular_acceleration_inertial_deg_s2" => Tuple.to_list(a)
            }

            phase =
              if correction > 0,
                do: Map.put(phase, "orientation_roundoff_correction_deg", correction),
                else: phase

            {nextq, nextw} = advance(q, w, a, d)
            # Roundoff after a braking phase must not accumulate a fictitious drift during a hold.
            nextw = if kind in ["brake", "slew_decelerate"], do: {0.0, 0.0, 0.0}, else: nextw
            {phase, {t + d, nextq, nextw}}
          end)

        plan =
          Map.merge(evidence, %{
            "status" => "supported_by_kinematic_model",
            "phases" => phases,
            "terminal_orientation_residual_deg" => Q.distance_deg(q, q1),
            "terminal_rate_residual_deg_s" => V.norm(V.subtract(w, w1))
          })

        check_torque(plan, limits)
    end
  end

  @doc false
  def check_torque(plan, %{rigid_body: model}) do
    torque = Orbital.Attitude.Motion.RigidBody.transition(plan, model)
    plan = Map.put(plan, "rigid_body_torque", torque)

    if torque["status"] == "supported" do
      {:ok, plan}
    else
      {:infeasible,
       Map.merge(plan, %{"status" => "violated", "reason" => "rigid_body_torque_exceeds_limit"})}
    end
  end

  def check_torque(plan, _limits), do: {:ok, plan}

  @doc false
  def leg_limits(limits, q, r, n),
    do:
      phase_limits(
        limits[:agility],
        q,
        r,
        n,
        limits.max_rate_deg_s,
        limits.max_accel_deg_s2,
        :slew
      )

  @doc false
  def endpoint_limits(p, limits, kind) do
    q = Q.new!(p["quaternion_wxyz"])
    w = List.to_tuple(p["angular_velocity_inertial_deg_s"])
    n = V.norm(w)

    {_, _, e} =
      phase_limits(limits.agility, q, w, n, limits.max_rate_deg_s, limits.max_accel_deg_s2, kind)

    {pose, t} = nominal_endpoint(q, w, n, limits, if(kind == :brake, do: 1, else: -1))
    {pose, t, e}
  end

  defp nominal_endpoint(q, w, speed, limits, sign) do
    {_, a, _} =
      phase_limits(limits.agility, q, w, speed, limits.max_rate_deg_s, limits.max_accel_deg_s2)

    t = speed / a
    {Q.multiply(Q.increment(V.scale(w, sign * t / 2)), q), t}
  end

  defp phase_limits(%{l: _} = m, q, r, s, v, a, kind) when s > 0,
    do: Envelope.phase(m, q, r, s, v, a, kind)

  defp phase_limits(m, q, r, s, v, a, _), do: phase_limits(m, q, r, s, v, a)

  defp phase_limits(nil, _, _, _, v, a), do: {v, a, nil}
  defp phase_limits(_, _, _, speed, v, a) when speed == 0, do: {v, a, :null}

  defp phase_limits(model, q, rotation, speed, v, a) do
    axis = Q.rotate(Q.inverse(q), V.scale(rotation, 1 / speed))
    {v, a, vb, ab} = Orbital.Attitude.Motion.Agility.limits_for_axis(model, axis, v, a)

    directional_evidence(axis, {v, a, vb, ab})
  end

  @doc false
  def directional_evidence(axis, {v, a, vb, ab}) do
    {v, a,
     %{
       "axis_body" => Tuple.to_list(axis),
       "rate_limit_deg_s" => v,
       "acceleration_limit_deg_s2" => a,
       "rate_binding" => vb,
       "acceleration_binding" => ab
     }}
  end

  @doc "Join an already running activity without reacquiring it at the same epoch."
  def acquire(source, destination, limits, request_id) do
    Orbital.Attitude.Motion.SavedMotion.acquire(
      source,
      destination,
      limits,
      request_id,
      fn ->
        if limits[:continuation_request_id] == request_id and
             source["epoch_s"] == destination["epoch_s"],
           do: continuity(source, destination, limits),
           else: transition(source, destination, limits)
      end
    )
  end

  @doc "Explicit zero-duration state continuity; no braking, slew, settling or future hold."
  def continuity(source, destination, limits) do
    Momentum.report(join(source, destination, limits), source, destination, limits)
  end

  defp join(source, destination, limits) do
    q = Q.distance_deg(source["quaternion_wxyz"], destination["quaternion_wxyz"])

    rate =
      V.norm(
        V.subtract(
          List.to_tuple(source["angular_velocity_inertial_deg_s"]),
          List.to_tuple(destination["angular_velocity_inertial_deg_s"])
        )
      )

    peak = V.norm(List.to_tuple(source["angular_velocity_inertial_deg_s"]))

    if source["epoch_s"] == destination["epoch_s"] and q <= 1.0e-8 and rate <= 1.0e-8 and
         peak <= limits.max_rate_deg_s do
      {:ok,
       %{
         "status" => "supported_by_declared_continuity",
         "source_epoch_s" => source["epoch_s"],
         "destination_epoch_s" => destination["epoch_s"],
         "available_s" => 0.0,
         "required_s" => 0.0,
         "time_margin_s" => 0.0,
         "brake_s" => 0.0,
         "ramp_s" => 0.0,
         "slew_s" => 0.0,
         "slew_angle_deg" => 0.0,
         "settling_s" => 0.0,
         "peak_rate_deg_s" => peak,
         "max_rate_deg_s" => limits.max_rate_deg_s,
         "max_accel_deg_s2" => limits.max_accel_deg_s2,
         "terminal_orientation_residual_deg" => q,
         "terminal_rate_residual_deg_s" => rate,
         "continuity_tolerance" => %{"orientation_deg" => 1.0e-8, "rate_deg_s" => 1.0e-8},
         "phases" => [
           %{
             "kind" => "continuation",
             "starts_after_s" => 0.0,
             "ends_after_s" => 0.0,
             "quaternion_wxyz" => source["quaternion_wxyz"],
             "angular_velocity_inertial_deg_s" => source["angular_velocity_inertial_deg_s"],
             "angular_acceleration_inertial_deg_s2" => [0, 0, 0]
           }
         ]
       }}
    else
      {:infeasible,
       %{
         "status" => "violated",
         "reason" => "activity_continuity_mismatch",
         "orientation_residual_deg" => q,
         "rate_residual_deg_s" => rate
       }}
    end
  end

  def at(plan, elapsed_s) do
    phases = Enum.filter(plan["phases"], &(&1["ends_after_s"] > &1["starts_after_s"]))
    phase = Enum.find(phases, &(elapsed_s <= &1["ends_after_s"])) || List.last(plan["phases"])

    dt =
      max(
        0.0,
        min(elapsed_s - phase["starts_after_s"], phase["ends_after_s"] - phase["starts_after_s"])
      )

    q = Q.new!(phase["quaternion_wxyz"])
    w = List.to_tuple(phase["angular_velocity_inertial_deg_s"])
    a = List.to_tuple(phase["angular_acceleration_inertial_deg_s2"])
    {q, w} = advance(q, w, a, dt)
    %{quaternion: q, angular_velocity_deg_s: w, angular_acceleration_deg_s2: a}
  end

  @doc "Right-sided mission-epoch motion query with translated phase-boundary clamping."
  def at_epoch(plan, epoch_s) do
    origin = plan["source_epoch_s"]
    phase = phase_at_epoch(plan, epoch_s)
    kinematics_at_phase(phase, origin, epoch_s)
  end

  @doc "Select the phase owning a right-sided mission-epoch attitude query."
  def phase_at_epoch(plan, epoch_s) do
    origin = plan["source_epoch_s"]
    phases = plan["phases"]

    Enum.find(phases, fn phase ->
      phase["ends_after_s"] > phase["starts_after_s"] and epoch_s < origin + phase["ends_after_s"]
    end) || List.last(phases)
  end

  @doc "Original-clock phase evaluation, including clipped saved phases."
  def kinematics_at_phase(phase, origin, epoch_s) do
    {source, elapsed} = phase_clock(phase, origin, epoch_s)
    phase_at(source, elapsed)
  end

  @doc "Resolve a saved phase and mission epoch to its original command and elapsed seconds."
  def phase_clock(phase, origin, epoch_s) do
    case phase["source_phase"] do
      nil ->
        duration = phase["ends_after_s"] - phase["starts_after_s"]

        elapsed =
          cond do
            epoch_s <= origin + phase["starts_after_s"] -> 0.0
            epoch_s >= origin + phase["ends_after_s"] -> duration
            true -> epoch_s - origin - phase["starts_after_s"]
          end

        {phase, elapsed}

      clock ->
        time = max(origin + phase["starts_after_s"], min(epoch_s, origin + phase["ends_after_s"]))
        phase_clock(clock["phase"], clock["source_epoch_s"], time)
    end
  end

  @doc "One-sided kinematics within a named generated phase, including its endpoints."
  def phase_at(phase, elapsed_s) do
    dt = max(0.0, min(elapsed_s, phase["ends_after_s"] - phase["starts_after_s"]))
    a = List.to_tuple(phase["angular_acceleration_inertial_deg_s2"])

    {q, w} =
      advance(
        Q.new!(phase["quaternion_wxyz"]),
        List.to_tuple(phase["angular_velocity_inertial_deg_s"]),
        a,
        dt
      )

    %{quaternion: q, angular_velocity_deg_s: w, angular_acceleration_deg_s2: a}
  end

  defp advance(q, w, a, t),
    do:
      {Q.multiply(Q.increment(V.add(V.scale(w, t), V.scale(a, t * t / 2))), q),
       V.add(w, V.scale(a, t))}
end
