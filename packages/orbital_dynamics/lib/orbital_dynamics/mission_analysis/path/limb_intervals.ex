defmodule OrbitalDynamics.MissionAnalysis.Path.LimbIntervals do
  @moduledoc false
  alias OrbitalDynamics.Vector3, as: V
  alias OrbitalDynamics.MissionAnalysis.RefinedScreen
  alias OrbitalDynamics.SphericalScene
  alias OrbitalDynamics.MissionAnalysis.Attitude.Motion
  alias OrbitalDynamics.Quaternion
  alias OrbitalDynamics.MissionAnalysis.Path.Checks.Angular

  def prepare(
        %{limb_refinement: refinement, path: %{sessions: sessions, policy: policy}},
        asset,
        plan
      ) do
    lookup = refinement.limb_lookup

    with {start, stop, q} <- terminal_hold(plan),
         %{rules: rules} <- policy.assets[asset.id],
         true <- is_function(lookup, 3),
         {:module, RefinedScreen} <- Function.info(lookup, :module) do
      for rule <- rules,
          %{module: Angular, session: %{kind: "body_limb"} = s} <- [sessions[{asset.id, rule.id}]],
          {a, b, center, reach} <- lookup.(refinement.state_at, s.scene, asset.id),
          center != :unknown,
          max(a, start) < min(b, stop),
          range =
            clearance_range(
              Quaternion.rotate(q, s.axis),
              center,
              reach,
              s.scene.body.equatorial_radius_km
            ),
          {lo, hi} <- [range],
          lo > s.low and hi < s.high do
        %{
          "rule_id" => rule.id,
          "starts_at_s" => max(a, start),
          "ends_at_s" => min(b, stop),
          "center_inertial_km" => Tuple.to_list(center),
          "reach_km" => reach,
          "lower_clearance_deg" => lo,
          "upper_clearance_deg" => hi,
          "quaternion_wxyz" => Tuple.to_list(q),
          "method" => "fixed_attitude_j2_limb_enclosure"
        }
      end
    else
      _ -> []
    end
  end

  def prepare(_, _, _), do: []

  def terminal_hold(plan) do
    phases = Enum.filter(plan["phases"], &(&1["ends_after_s"] > &1["starts_after_s"]))

    with %{} = phase <- List.last(phases),
         true <- fixed_hold?(phase),
         start = plan["source_epoch_s"] + phase["starts_after_s"],
         stop = plan["source_epoch_s"] + phase["ends_after_s"],
         q = Quaternion.new!(Motion.at_epoch(plan, start).quaternion),
         true <- q === Quaternion.new!(Motion.at_epoch(plan, stop).quaternion) do
      {start, stop, q}
    else
      _ -> nil
    end
  end

  defp fixed_hold?(phase) do
    phase["kind"] == "hold" and phase["source_phase"] == nil and
      Enum.all?(phase["angular_velocity_inertial_deg_s"], &(&1 == 0)) and
      Enum.all?(phase["angular_acceleration_inertial_deg_s2"], &(&1 == 0))
  end

  # A ball exterior to the body subtends a cone of half-angle asin(d/r).
  # Its possible radii [r-d,r+d] independently bound the apparent body radius.
  def clearance_range(axis, center, d, radius) do
    r = V.norm(center)

    if r - d > radius do
      nadir = V.scale(center, -1.0 / r)
      angle = :math.atan2(V.norm(V.cross(axis, nadir)), V.dot(axis, nadir))
      spread = :math.asin(d / r)

      {SphericalScene.degrees(angle - spread - :math.asin(radius / (r - d))) - 1.0e-8,
       SphericalScene.degrees(angle + spread - :math.asin(radius / (r + d))) + 1.0e-8}
    end
  end

  def index(proofs, reference_field \\ "interval_proof_index") do
    proofs
    |> Enum.with_index()
    |> Enum.group_by(fn {p, _} -> p["rule_id"] end, fn {p, i} ->
      {p["starts_at_s"], p["ends_at_s"], List.to_tuple(p["quaternion_wxyz"]),
       List.to_tuple(p["center_inertial_km"]), p["reach_km"],
       %{"rule_id" => p["rule_id"], "status" => "supported", reference_field => i}}
    end)
  end

  def result(index, rule, state, point, scene) do
    t = state.epoch.seconds_since_j2000

    with intervals when is_list(intervals) <- index[rule],
         {_, _, _, _, _, result} <-
           Enum.find(intervals, fn {a, b, q, center, reach, _} ->
             a <= t and t <= b and q === point.quaternion and
               V.norm(V.subtract(state.position_km, center)) <= reach
           end),
         {:ok, _} <- SphericalScene.environment_at(scene, state) do
      result
    else
      _ -> nil
    end
  end
end
