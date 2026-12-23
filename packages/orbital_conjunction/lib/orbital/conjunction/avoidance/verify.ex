defmodule Orbital.Conjunction.Avoidance.Verify do
  @moduledoc false
  alias Orbital.Conjunction.Avoidance.{Arc, Sensitivity}
  alias Orbital.Foundation.{Matrix, Epoch, Maneuver.FiniteBurn}
  alias Orbital.Foundation.Vector3, as: V
  alias Orbital.Astro.LocalOrbitalFrame
  alias Orbital.Astro.EarthOrientation.Matrix, as: Rotation

  def trial(c, epoch, dir, s, stop) do
    burn = Sensitivity.burn(c, epoch, dir, s)
    noise = Sensitivity.prior(burn, c.gates) |> Matrix.psd_factor(3) |> Arc.take()
    selectors = for k <- [:dv_1, :dv_2, :dv_3], do: {:maneuver, :avoid, k}
    replay(c, epoch, burn, selectors, noise, stop, s)
  end

  defp replay(c, epoch, burn, selectors, noise, stop, s) do
    scenario = %{
      c.scenario
      | initial_state: epoch.state,
        duration_s: stop - epoch.time,
        maneuvers: [burn]
    }

    arc = Arc.integrate(scenario, c.forces, c.integrator, selectors, epoch.time)
    e = Arc.encounter(c, arc, epoch.seed, noise)

    point = %{
      time_s: e.time_s,
      miss_km: e.miss_km,
      pc: Arc.assess(e, c.radius_km).probability,
      dv_m_s: s
    }

    {point, e, arc}
  end

  # Only the selected endpoint needs a post-encounter trajectory. Restart
  # without variational columns and keep the mass after the impulse.
  def extend(c, arc, s) do
    start = elem(c.window_s, 1)
    stop = if c.catalog, do: elem(elem(c.catalog.grid, c.catalog.m - 2), 1), else: start
    stop = Enum.reduce(c.impact_s, stop, &max/2)

    if stop > start do
      sc = c.scenario.spacecraft
      craft = %{sc | propellant_mass_kg: sc.propellant_mass_kg - fuel(c, s)}

      coast = %{
        c.scenario
        | spacecraft: craft,
          initial_state: Arc.state(arc, start),
          duration_s: stop - start
      }

      result =
        Orbital.Astro.Propagators.Numerical.propagate_at(coast, c.forces, c.integrator, [
          coast.duration_s
        ])
        |> Arc.take()

      Map.put(arc, :tail, %{dense: result.assumptions.dense_ephemeris, offset: start})
    else
      arc
    end
  end

  def evidence(c, e) do
    p =
      Arc.assess(e, c.radius_km,
        pc3d: c.pc3d,
        max_probability: true,
        offset_variation: [centre: :declared_tca]
      )

    %{
      pc: p.probability,
      coppola_bounds_s: p.coppola_bounds_s,
      max_probability: p.max_probability,
      variation: p.offset_variation,
      review_reasons: refine(reasons(p, c.max_half_width_s), p.pc3d, c.threshold),
      npd: p.npd,
      remediated: p.remediated?
    }
    |> Map.merge(if p.pc3d, do: %{pc3d: p.pc3d}, else: %{})
  end

  defp refine(reasons, nil, _), do: reasons
  defp refine(reasons, %{status: :skipped}, _), do: reasons

  defp refine(reasons, %{status: :converged, review?: false, nc: nc}, {:pc, limit})
       when nc <= limit,
       do:
         reasons -- [:variation_exceeded, :variation_unavailable, :all_underflow, :long_encounter]

  defp refine(reasons, %{status: :converged, nc: nc}, {:pc, limit}) when nc > limit,
    do: [:pc3d_exceeded | reasons]

  defp refine(reasons, _, _), do: [:pc3d_review | reasons]

  def reasons(p, limit) do
    v = p.offset_variation

    for {reason, true} <- [
          npd:
            Enum.any?(p.npd, &elem(&1, 1)) or
              Enum.any?(Map.get(v, :covariance_npd, %{}), &elem(&1, 1)),
          remediated: p.remediated?,
          variation_unavailable: v.status != :converged,
          variation_exceeded: v[:exceeds_boundary?],
          all_underflow: v[:reason] == :all_underflow,
          long_encounter: is_number(v[:half_width_s]) and v.half_width_s > limit
        ],
        do: reason
  end

  def conflict(c, a, b) do
    cond do
      a < c.earliest_s -> :before_command
      Enum.any?(c.blackouts_s, fn {x, y} -> a <= y and b >= x end) -> :blackout
      true -> nil
    end
  end

  defp sma(s, mu),
    do: 1 / (2 / V.norm(s.position_km) - V.dot(s.velocity_km_s, s.velocity_km_s) / mu)

  defp motion(c, s) do
    mu = c.scenario.central_body.mu_km3_s2
    :math.sqrt(mu / sma(s, mu) ** 3)
  end

  def impacts(c, arc) do
    for {t, a} <- Enum.zip(c.impact_s, c.impact_states) do
      b = Arc.state(arc, t)
      basis = LocalOrbitalFrame.prepare(a, :rtn, :inertial) |> Arc.take()
      {r, y, _} = offset = Rotation.rotate(basis.matrix, V.subtract(b.position_km, a.position_km))
      phase = :math.atan2(y, V.norm(a.position_km) + r)
      mu = c.scenario.central_body.mu_km3_s2

      %{
        time_s: t,
        rtn_km: offset,
        phase_rad: phase,
        approximate_time_shift_s: -phase / motion(c, a),
        delta_a_km: sma(b, mu) - sma(a, mu)
      }
    end
  end

  def fuel(c, s) do
    sc = c.scenario.spacecraft
    (sc.dry_mass_kg + sc.propellant_mass_kg) * (1 - :math.exp(-s / (c.isp_s * 9.80665)))
  end

  def finite(%{thrust_n: nil}, _, _, _, _), do: nil

  def finite(c, epoch, dir, s, e) do
    duration = fuel(c, s) * c.isp_s * 9.80665 / c.thrust_n
    t = epoch.time - duration / 2
    stop = t + duration

    info = %{
      duration_s: duration,
      period_fraction: duration * motion(c, epoch.state) / (2 * :math.pi()),
      impulsive_clean_pc: Arc.assess(%{e | cp: e.clean}, c.radius_km).probability,
      conflict: conflict(c, t, stop)
    }

    cond do
      t < 0 or stop >= elem(c.window_s, 0) or duration <= 0 ->
        Map.merge(info, %{status: :unavailable, reason: :outside_window})

      true ->
        try do
          start = Sensitivity.epoch(c, t)

          burn =
            FiniteBurn.new!(
              :finite,
              Epoch.add(c.scenario.initial_state.epoch, t),
              duration,
              c.thrust_n,
              c.isp_s,
              dir,
              :rtn
            )

          {point, _, _} = replay(c, start, burn, [], nil, elem(c.window_s, 1), s)
          Map.merge(info, %{status: :evaluated, point: point})
        catch
          {:trade, reason} -> Map.merge(info, %{status: :unavailable, reason: inspect(reason)})
        end
    end
  end
end
