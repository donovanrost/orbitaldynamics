defmodule OrbitalDynamics.MissionAnalysis.Path.BeamIntervals do
  @moduledoc false
  alias OrbitalDynamics.{Epoch, Vector3}
  alias OrbitalDynamics.MissionAnalysis.RefinedScreen
  alias OrbitalDynamics.SphericalScene
  alias OrbitalDynamics.Quaternion
  alias OrbitalDynamics.SphericalScene.CampaignEnvironment
  alias OrbitalDynamics.MissionAnalysis.Path.{Checks.ReflectedBeam, LimbIntervals}

  def prepare(
        %{limb_refinement: %{beam_intervals: true} = refinement, path: path},
        asset,
        plan,
        mode
      ) do
    lookup = refinement.limb_lookup

    with {start, stop, q} <- LimbIntervals.terminal_hold(plan),
         %{rules: rules, modes: modes} <- path.policy.assets[asset.id],
         %{"optical_behavior" => "reflecting"} <- modes[mode],
         true <- is_function(lookup, 3),
         {:module, RefinedScreen} <- Function.info(lookup, :module) do
      for rule <- rules,
          %{module: ReflectedBeam, session: s} <- [path.sessions[{asset.id, rule.id}]],
          s.back in ["two_sided_reflecting_by_assumption", "non_reflecting_by_assumption"],
          {sun, drift, rotation, rotation_drift} <-
            List.wrap(environment_arc(s.scene, start, stop)),
          radius = s.scene.body.equatorial_radius_km,
          caps = Enum.map(s.regions, &region_cap(&1, rotation, radius)),
          normal = Quaternion.rotate(q, s.normal),
          beam = Vector3.subtract(Vector3.scale(normal, 2 * Vector3.dot(normal, sun)), sun),
          {a, b, center, d} <- lookup.(refinement.state_at, s.scene, asset.id),
          center != :unknown and max(a, start) < min(b, stop),
          {lo, _} <- List.wrap(LimbIntervals.clearance_range(beam, center, d, radius)),
          proof <-
            List.wrap(
              block_proof(lo - drift, drift, s.cone, caps, center, d, radius, rotation_drift)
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

  defp block_proof(clearance, sun_drift, cone, caps, center, reach, radius, rotation_drift) do
    if clearance > cone + ReflectedBeam.guard_deg() do
      %{
        "method" => "fixed_hold_reflected_cone_misses_body",
        "min_axis_limb_clearance_deg" => clearance,
        "max_sun_drift_deg" => sun_drift,
        "cone_half_angle_deg" => cone
      }
    else
      case hidden_margin(caps, center, reach, radius, rotation_drift) do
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

  defp region_cap(region, rotation, radius) do
    lat = SphericalScene.radians(region.lat)
    lon = SphericalScene.radians(region.lon) + rotation

    {{:math.cos(lat) * :math.cos(lon), :math.cos(lat) * :math.sin(lon), :math.sin(lat)},
     region.radius / radius}
  end

  # Triangle inequality on the unit sphere: subtract spacecraft direction
  # drift, cap-center rotation and cap radius from the initial separation.
  # At maximum orbital radius the visible surface cap is widest.
  @doc false
  def hidden_margin([], _, _, _, _), do: nil

  def hidden_margin(caps, center, reach, radius, rotation_drift) do
    r = Vector3.norm(center)

    if r - reach > radius do
      allowance = :math.asin(reach / r) + rotation_drift + :math.acos(radius / (r + reach))

      Enum.reduce_while(caps, nil, fn {axis, cap}, minimum ->
        angle = :math.atan2(Vector3.norm(Vector3.cross(center, axis)), Vector3.dot(center, axis))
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
         %{environment_provider: CampaignEnvironment, environment_config: dataset},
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
         {:ok, first} <- CampaignEnvironment.at(Epoch.new!(a, :utc), dataset),
         {:ok, last} <- CampaignEnvironment.at(Epoch.new!(b, :utc), dataset),
         x = List.to_tuple(first.sun_direction),
         y = List.to_tuple(last.sun_direction),
         dot = Vector3.dot(x, y),
         true <- dot > 0 do
      # The provider linearly interpolates unwrapped Earth rotation in this
      # same bracket. The full endpoint difference bounds every cap's drift.
      {x, SphericalScene.degrees(:math.atan2(Vector3.norm(Vector3.cross(x, y)), dot)) + 1.0e-8,
       first.rotation_angle_rad, abs(last.rotation_angle_rad - first.rotation_angle_rad)}
    else
      _ -> nil
    end
  end

  defp environment_arc(_, _, _), do: nil
end
