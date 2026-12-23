defmodule Orbital.MissionReference.ReferenceResolution.LimbIntervals do
  @moduledoc false
  alias Orbital.MissionReference.ReferenceResolution.RefinedScreen
  alias Orbital.Foundation.Quaternion
  alias Orbital.MissionAnalysis.Path.{Checks.Angular, Clearance}

  def prepare(
        %{limb_refinement: refinement, path: %{sessions: sessions, policy: policy}},
        asset,
        plan
      ) do
    lookup = refinement.path_state

    with {start, stop, q} <- Clearance.terminal_hold(plan),
         %{rules: rules} <- policy.assets[asset.id],
         true <- is_function(lookup, 3),
         {:module, RefinedScreen} <- Function.info(lookup, :module) do
      model =
        if Map.get(asset.trajectory, :assumptions)["trajectory_provider"],
          do: "cubic_hermite",
          else: "j2"

      for rule <- rules,
          %{module: Angular, session: %{kind: kind} = s} <- [sessions[{asset.id, rule.id}]],
          kind in ["body_limb", "moon_limb"],
          # A multi-anchor Earth ball can extend beneath the surface in LEO.
          # Use the tighter single-anchor cells for lunar parallax.
          key = if(kind == "moon_limb", do: {:centered_cells, asset.id}, else: asset.id),
          {a, b, center, reach} <- lookup.(refinement.state_at, s.scene, key),
          center != :unknown,
          max(a, start) < min(b, stop),
          range =
            Clearance.fixed_range(
              Quaternion.rotate(q, s.axis),
              s,
              {max(a, start), min(b, stop), center, reach}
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
          "method" =>
            "fixed_attitude_#{model}_#{if kind == "moon_limb", do: "moon", else: "limb"}_enclosure"
        }
      end
    else
      _ -> []
    end
  end

  def prepare(_, _, _), do: []
end
