defmodule Orbital.Reflector.Path.BeamIntervals do
  @moduledoc false
  alias Orbital.Foundation.{Epoch, Vector3}
  alias Orbital.Astro.{SphericalScene, SurfaceCap}
  alias Orbital.Foundation.Quaternion
  alias Orbital.Astro.Environment.CachedEnvironment
  alias Orbital.{Reflector.Path.Checks.ReflectedBeam, MissionAnalysis.Path.Clearance}

  def prepare(
        %{limb_refinement: %{beam_intervals: true} = refinement, path: path},
        asset,
        plan,
        mode
      ) do
    lookup = refinement.limb_lookup

    with {start, stop, q} <- Clearance.terminal_hold(plan),
         %{rules: rules, modes: modes} <- path.policy.assets[asset.id],
         %{"optical_behavior" => "reflecting"} <- modes[mode],
         true <- is_function(lookup, 3) do
      for rule <- rules,
          %{module: ReflectedBeam, session: s} <- [path.sessions[{asset.id, rule.id}]],
          s.back in ["two_sided_reflecting_by_assumption", "non_reflecting_by_assumption"],
          {sun, drift, rotation, rotation_drift} <-
            List.wrap(environment_arc(s.scene, start, stop)),
          surface = s.surface,
          normal = Quaternion.rotate(q, s.normal),
          beam = Vector3.subtract(Vector3.scale(normal, 2 * Vector3.dot(normal, sun)), sun),
          {a, b, center, d} <- lookup.(refinement.state_at, s.scene, asset.id),
          center != :unknown and max(a, start) < min(b, stop),
          {lo, _} <- List.wrap(Clearance.clearance_range(beam, center, d, surface.a)),
          proof <-
            List.wrap(
              block_proof(
                lo - drift,
                drift,
                s.cone,
                s.regions,
                SphericalScene.fixed(rotation, center),
                d,
                surface,
                rotation_drift
              )
            ) do
        Map.merge(proof, %{
          "rule_id" => rule.id,
          "starts_at_s" => max(a, start),
          "ends_at_s" => min(b, stop),
          "center_inertial_km" => Tuple.to_list(center),
          "reach_km" => d,
          "quaternion_wxyz" => Tuple.to_list(q)
        })
      end
    else
      _ -> []
    end
  end

  def prepare(_, _, _, _), do: []

  defp block_proof(clearance, sun_drift, cone, caps, center, reach, surface, rotation_drift) do
    if clearance > cone + ReflectedBeam.guard_deg() do
      %{
        "method" => "fixed_hold_reflected_cone_misses_body",
        "min_axis_limb_clearance_deg" => clearance,
        "max_sun_drift_deg" => sun_drift,
        "cone_half_angle_deg" => cone
      }
    else
      case hidden_margin(caps, center, reach, surface, rotation_drift) do
        nil ->
          nil

        margin ->
          %{
            "method" => "all_exclusion_regions_below_horizon",
            "region_count" => length(caps),
            "min_region_horizon_clearance_deg" => margin,
            "max_region_rotation_deg" => SphericalScene.degrees(rotation_drift)
          }
      end
    end
  end

  # At the bracket start, map the position-ball centre into fixed axes.
  # Its angular spread asin(d/r) plus arbitrary Earth rotation drift grows
  # by at most a/b under scaling. Since |T S| <= (a/b)(r+d), the scaled
  # horizon acos(a/|T S|) is at most acos(b/(r+d)). Subtract the entire
  # scaled disk radius as well before certifying that every edge is hidden.
  @doc false
  def hidden_margin([], _, _, _, _), do: nil

  def hidden_margin(caps, center, reach, surface, rotation_drift) do
    r = Vector3.norm(center)

    if r - reach > surface.a do
      allowance =
        SurfaceCap.spread(surface, :math.asin(reach / r) + rotation_drift) +
          :math.acos(surface.b / (r + reach))

      scaled = SurfaceCap.scaled(surface, center)

      Enum.reduce_while(caps, nil, fn %{axis: axis, angle: cap}, minimum ->
        angle = SurfaceCap.separation(scaled, axis)
        margin = SphericalScene.degrees(angle - cap - allowance) - 1.0e-8

        if margin > ReflectedBeam.guard_deg(),
          do: {:cont, if(minimum == nil, do: margin, else: min(minimum, margin))},
          else: {:halt, nil}
      end)
    end
  end

  # Within one campaign interpolation bracket the solar position traces a line
  # segment. Its normalized direction stays on the minor arc between endpoints.
  # Specular reflection about a fixed unit normal preserves angular distances.
  defp environment_arc(
         %{environment_provider: CachedEnvironment, environment_config: dataset},
         a,
         b
       ) do
    bracket =
      dataset.samples
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.find(fn [left, right] ->
        left.seconds_since_j2000 <= a and b <= right.seconds_since_j2000
      end)

    with [left, right] <- bracket,
         true <- Vector3.dot(left.sun_position_km, right.sun_position_km) > 0,
         {:ok, first} <- CachedEnvironment.at(Epoch.new!(a, :utc), dataset),
         {:ok, last} <- CachedEnvironment.at(Epoch.new!(b, :utc), dataset),
         x = List.to_tuple(first.sun_direction),
         y = List.to_tuple(last.sun_direction),
         dot = Vector3.dot(x, y),
         true <- dot > 0 do
      {x, SphericalScene.degrees(:math.atan2(Vector3.norm(Vector3.cross(x, y)), dot)) + 1.0e-8,
       first, CachedEnvironment.angular_speed_bound() * (b - a)}
    else
      _ -> nil
    end
  end

  defp environment_arc(_, _, _), do: nil
end
