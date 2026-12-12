defmodule Orbital.ManeuverDesign.Designs do
  @moduledoc """
  Circular, bound two-body seeds for full-force targeting. Distances are km,
  times are elapsed seconds and angles are radians. Each constructor receives
  a base Problem with the caller's forces, scenario and integration settings.
  """
  alias Orbital.ManeuverDesign.{Control, Goal, Problem}
  alias Orbital.Foundation.{Epoch, Vector3}
  alias Orbital.Foundation.Maneuver.{FiniteBurn, ImpulsiveBurn}

  @doc "Circular-to-circular two-impulse transfer, or three impulses with :intermediate_radius."
  def raising(%Problem{} = base, r2, opts \\ []) do
    with {:ok, r1, _, _} <- circular(base),
         true <- is_number(r2) and r2 > r1 do
      departure = Keyword.get(opts, :departure, 120.0)
      intermediate = opts[:intermediate_radius]
      mu = base.mu

      legs =
        cond do
          intermediate == nil ->
            [{r1, r2}]

          is_number(intermediate) and intermediate > r2 ->
            [{r1, intermediate}, {intermediate, r2}]

          true ->
            []
        end

      if legs == [] do
        {:error, :invalid_intermediate_radius}
      else
        {times, speeds, arrival, final_speed} =
          Enum.reduce(legs, {[], [], departure, speed(mu, r1)}, fn {from, to}, {ts, ds, t, v} ->
            a = (from + to) / 2

            {ts ++ [t], ds ++ [vis_viva(mu, from, a) - v], t + period(mu, a) / 2,
             vis_viva(mu, to, a)}
          end)

        burns =
          Enum.zip(times ++ [arrival], speeds ++ [speed(mu, r2) - final_speed])
          |> Enum.with_index(1)
          |> Enum.map(fn {{t, dv}, i} ->
            impulse(base, "transfer-#{i}", t, {0, dv, 0}, opts)
          end)

        with {:ok, burns, controls} <- transfer_controls(base, burns, opts) do
          start = finish(base, List.last(burns)) + Keyword.get(opts, :coast, 60.0)
          nodes = observation(opts, start, period(mu, r2))
          goals = shape_goals(nodes, r2)

          seed =
            cond do
              opts[:thrust_n] -> :finite_transfer
              intermediate -> :bi_elliptic
              true -> :hohmann
            end

          base = %{
            base
            | impulsive_seed_delta_v_km_s:
                if(opts[:thrust_n],
                  do: Enum.sum_by(speeds ++ [speed(mu, r2) - final_speed], &abs/1)
                )
          }

          build(base, seed, burns, controls, goals)
        end
      end
    else
      false -> {:error, :invalid_target_radius}
      error -> error
    end
  end

  defp transfer_controls(base, burns, opts) do
    if thrust = opts[:thrust_n] do
      isp = opts[:isp_s]

      if not (is_number(isp) and isp > 0 and is_number(thrust) and thrust > 0) do
        {:error, :invalid_propulsion}
      else
        sc = base.scenario.spacecraft

        {finite, _} =
          Enum.map_reduce(burns, sc.dry_mass_kg + sc.propellant_mass_kg, fn b, m ->
            dv = elem(b.delta_v_km_s, 1)
            consumed = m * (1 - :math.exp(-abs(dv) * 1000 / (isp * 9.80665)))
            duration = consumed * isp * 9.80665 / thrust

            f =
              FiniteBurn.new!(
                b.id,
                Epoch.shift(b.epoch, -duration / 2),
                duration,
                thrust,
                isp,
                {sign(dv), 0, 0},
                :vnc
              )

            {f, m - consumed}
          end)

        if hd(finite).epoch.seconds_since_j2000 <
             base.scenario.initial_state.epoch.seconds_since_j2000 do
          {:error, :insufficient_lead_in}
        else
          cs =
            Enum.flat_map(finite, fn f ->
              [
                control(f.id, :duration, f.duration_s, 0.001, 5 * f.duration_s),
                control(f.id, :start, 60, 0, base.scenario.duration_s),
                control(f.id, :point_u, 0.05, -1, 1)
              ]
            end)

          {:ok, finite, cs}
        end
      end
    else
      cs = Enum.map(burns, &dv_control(&1.id, :dv_2))
      last = List.last(burns)
      {:ok, burns, cs ++ [control(last.id, :epoch, 60, 0, base.scenario.duration_s)]}
    end
  end

  @doc "Reach an absolute true longitude at deadline after restoring the original circular orbit."
  def phase_at(base, longitude, deadline, opts \\ []) do
    with {:ok, r, _, _} <- circular(base),
         {:ok, l, _} <- Goal.value_gradient(base.scenario.initial_state, :longitude, base.mu) do
      shift = Goal.residual(longitude, l + mean_motion(base.mu, r) * deadline, true)
      phasing(base, r, shift, longitude, deadline, :absolute_phasing, opts)
    end
  end

  @doc "Return to the departure point after integer phasing revolutions and gain the requested phase."
  def phase_return(base, shift, deadline, opts \\ []) do
    with {:ok, r, _, _} <- circular(base),
         {:ok, l, _} <- Goal.value_gradient(base.scenario.initial_state, :longitude, base.mu) do
      phasing(
        base,
        r,
        shift,
        l + mean_motion(base.mu, r) * deadline + shift,
        deadline,
        :return_phasing,
        opts
      )
    end
  end

  defp phasing(base, r, shift, longitude, deadline, seed, opts) do
    n = mean_motion(base.mu, r)
    earliest = Keyword.get(opts, :departure, 0.0)

    if not (is_number(deadline) and deadline <= base.scenario.duration_s and is_number(earliest) and
              earliest >= 0 and earliest < deadline) do
      {:error, :invalid_phasing_interval}
    else
      phasing_candidates(base, r, shift, longitude, deadline, seed, opts, earliest, n)
    end
  end

  defp phasing_candidates(base, r, shift, longitude, deadline, seed, opts, earliest, n) do
    max_k = floor((n * (deadline - earliest) + shift) / (2 * :math.pi()))

    min_radius =
      Keyword.get(opts, :minimum_radius, base.scenario.central_body.equatorial_radius_km)

    candidates =
      for k <- 1..max_k//1,
          t = (2 * :math.pi() * k - shift) / n,
          t > 0 and t + earliest < deadline,
          a = :math.pow(base.mu * :math.pow(t / (2 * :math.pi() * k), 2), 1 / 3),
          2 * a - r > min_radius,
          do:
            {abs(vis_viva(base.mu, r, a) - speed(base.mu, r)),
             vis_viva(base.mu, r, a) - speed(base.mu, r), t}

    case Enum.min(candidates, fn -> nil end) do
      nil ->
        {:error, :no_feasible_phasing_orbit}

      {_, dv, t} ->
        burns = [
          impulse(base, "depart", earliest, {0, dv, 0}, opts),
          impulse(base, "restore", earliest + t, {0, -dv, 0}, opts)
        ]

        {at, target, fourth_control} =
          if seed == :return_phasing do
            # Hold the restoration epoch fixed. Evaluate on the outgoing side
            # one microsecond later, advancing the target by the same coast.
            sample = earliest + t + 1.0e-6
            {sample, longitude - n * (deadline - sample), dv_control("depart", :dv_1)}
          else
            {deadline, longitude, control("restore", :epoch, 60, earliest, deadline)}
          end

        controls = [
          dv_control("depart", :dv_2),
          dv_control("restore", :dv_2),
          dv_control("restore", :dv_1),
          fourth_control
        ]

        controls =
          if seed == :absolute_phasing,
            do: [dv_control("depart", :dv_1) | controls],
            else: controls

        goals =
          shape_goals(%{at: at}, r) ++
            [goal(:longitude, target, 1.0e-9, %{at: at})]

        build(base, seed, burns, controls, goals)
    end
  end

  @doc "One tangential drag-makeup impulse targeting time-averaged semimajor axis."
  def maintenance(base, t, window, target_a, opts \\ []) do
    with {:ok, a, _} <- Goal.value_gradient(base.scenario.initial_state, :a, base.mu) do
      dv =
        Keyword.get(
          opts,
          :seed_dv_km_s,
          max(1.0e-6, (target_a - a) * speed(base.mu, a) / (2 * a))
        )

      b = impulse(base, Keyword.get(opts, :id, "makeup"), t, {0, dv, 0}, opts)

      build(base, :drag_makeup, [b], [dv_control(b.id, :dv_2)], [
        goal(:a, target_a, 1.0e-6, %{window: window})
      ])
    end
  end

  @doc "Change to the requested inclination and ascending node at the next common node."
  def plane_change(base, i, raan, opts \\ []) do
    with {:ok, r, rhat, h} <- circular(base) do
      target = {:math.sin(i) * :math.sin(raan), -:math.sin(i) * :math.cos(raan), :math.cos(i)}
      intersection = Vector3.cross(h, target)

      cond do
        i <= 0 or i >= :math.pi() ->
          {:error, :singular_target_plane}

        Vector3.norm(intersection) < 1.0e-12 ->
          {:error, :degenerate_common_node}

        true ->
          node = unit(intersection)
          angle = :math.atan2(Vector3.dot(node, Vector3.cross(h, rhat)), Vector3.dot(node, rhat))

          {node, angle} =
            if angle < 0, do: {Vector3.scale(node, -1), angle + :math.pi()}, else: {node, angle}

          t = angle / mean_motion(base.mu, r)
          vt = Vector3.cross(target, node)

          dv =
            {0, speed(base.mu, r) * (Vector3.dot(vt, Vector3.cross(h, node)) - 1),
             speed(base.mu, r) * Vector3.dot(vt, h)}

          b = impulse(base, "plane", t, dv, opts)
          at = %{at: t + Keyword.get(opts, :coast, 60.0)}

          cs = [
            dv_control(b.id, :dv_2),
            dv_control(b.id, :dv_3),
            control(b.id, :epoch, 60, 0, base.scenario.duration_s)
          ]

          build(base, :plane_change, [b], cs, [
            goal(:inclination, i, 1.0e-9, at),
            goal(:raan, raan, 1.0e-9, at),
            goal(:a, r, 1.0e-6, at)
          ])
      end
    end
  end

  defp circular(base) do
    s = base.scenario.initial_state
    r = Vector3.norm(s.position_km)
    h = Vector3.cross(s.position_km, s.velocity_km_s)

    if r > 0 and Vector3.norm(h) > 0 and
         abs(Vector3.norm(s.velocity_km_s) / speed(base.mu, r) - 1) < 1.0e-6 and
         abs(Vector3.dot(unit(s.position_km), unit(s.velocity_km_s))) < 1.0e-6 do
      {:ok, r, unit(s.position_km), unit(h)}
    else
      {:error, :circular_seed_required}
    end
  end

  defp impulse(base, id, t, dv, opts),
    do:
      ImpulsiveBurn.new!(id, Epoch.shift(base.scenario.initial_state.epoch, t), dv, :rtn,
        isp_s: opts[:isp_s]
      )

  defp finish(base, b),
    do:
      b.epoch.seconds_since_j2000 - base.scenario.initial_state.epoch.seconds_since_j2000 +
        Map.get(b, :duration_s, 0)

  defp observation(opts, t, period),
    do: if(Keyword.get(opts, :averaged, true), do: %{window: {t, period, 32}}, else: %{at: t})

  defp shape_goals(nodes, a),
    do: [goal(:a, a, 1.0e-6, nodes), goal(:ex, 0, 1.0e-9, nodes), goal(:ey, 0, 1.0e-9, nodes)]

  defp goal(q, v, tol, nodes), do: Map.merge(nodes, %{quantity: q, target: v, tolerance: tol})
  defp dv_control(id, p), do: control(id, p, 0.05, -20, 20)

  defp control(id, p, scale, lo, hi),
    do: %Control{
      burn_id: id,
      parameter: p,
      scale: scale,
      lower: lo,
      upper: hi,
      max_step: 10 * scale
    }

  defp build(base, seed, burns, controls, goals) do
    p = %{
      base
      | scenario: %{base.scenario | maneuvers: base.scenario.maneuvers ++ burns},
        seed: seed,
        controls: controls,
        goals: goals
    }

    with {:ok, _, _} <- Problem.prepare(p), do: {:ok, p}
  end

  defp period(mu, r), do: 2 * :math.pi() / mean_motion(mu, r)
  defp mean_motion(mu, r), do: :math.sqrt(mu / (r * r * r))
  defp speed(mu, r), do: :math.sqrt(mu / r)
  defp vis_viva(mu, r, a), do: :math.sqrt(mu * (2 / r - 1 / a))
  defp unit(v), do: Vector3.scale(v, 1 / Vector3.norm(v))
  defp sign(v) when v < 0, do: -1
  defp sign(_), do: 1
end
