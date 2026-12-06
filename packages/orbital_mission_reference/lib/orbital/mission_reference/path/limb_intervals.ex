defmodule Orbital.MissionReference.Path.LimbIntervals do
  @moduledoc false
  alias Orbital.MissionReference.ReferenceResolution.RefinedScreen
  alias Orbital.Foundation.Quaternion
  alias Orbital.MissionAnalysis.Path.{Checks.Angular, Clearance}

  def prepare(
        %{limb_refinement: refinement, path: %{sessions: sessions, policy: policy}},
        asset,
        plan
      ) do
    lookup = refinement.limb_lookup

    with {start, stop, q} <- Clearance.terminal_hold(plan),
         %{rules: rules} <- policy.assets[asset.id],
         true <- is_function(lookup, 3),
         {:module, RefinedScreen} <- Function.info(lookup, :module) do
      for rule <- rules,
          %{module: Angular, session: %{kind: "body_limb"} = s} <- [sessions[{asset.id, rule.id}]],
          {a, b, center, reach} <- lookup.(refinement.state_at, s.scene, asset.id),
          center != :unknown,
          max(a, start) < min(b, stop),
          range =
            Clearance.clearance_range(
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
end
