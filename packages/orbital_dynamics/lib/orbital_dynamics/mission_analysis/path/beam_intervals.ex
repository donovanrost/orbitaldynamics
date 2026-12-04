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
          {sun, drift} <- List.wrap(sun_arc(s.scene, start, stop)),
          normal = Quaternion.rotate(q, s.normal),
          beam = Vector3.subtract(Vector3.scale(normal, 2 * Vector3.dot(normal, sun)), sun),
          {a, b, center, d} <- lookup.(refinement.state_at, s.scene, asset.id),
          center != :unknown and max(a, start) < min(b, stop),
          {lo, _} <-
            List.wrap(
              LimbIntervals.clearance_range(beam, center, d, s.scene.body.equatorial_radius_km)
            ),
          lo - drift > s.cone + ReflectedBeam.guard_deg() do
        %{
          "method" => "fixed_hold_reflected_cone_misses_body",
          "rule_id" => rule.id,
          "starts_at_s" => max(a, start),
          "ends_at_s" => min(b, stop),
          "center_inertial_km" => Tuple.to_list(center),
          "reach_km" => d,
          "quaternion_wxyz" => Tuple.to_list(q),
          "min_axis_limb_clearance_deg" => lo - drift,
          "max_sun_drift_deg" => drift,
          "cone_half_angle_deg" => s.cone
        }
      end
    else
      _ -> []
    end
  end

  def prepare(_, _, _, _), do: []

  # Within one campaign interpolation bracket the solar position traces a line
  # segment. Its normalized direction stays on the minor arc between endpoints.
  # Specular reflection about a fixed unit normal preserves angular distances.
  defp sun_arc(%{environment_provider: CampaignEnvironment, environment_config: dataset}, a, b) do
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
      {x, SphericalScene.degrees(:math.atan2(Vector3.norm(Vector3.cross(x, y)), dot)) + 1.0e-8}
    else
      _ -> nil
    end
  end

  defp sun_arc(_, _, _), do: nil
end
