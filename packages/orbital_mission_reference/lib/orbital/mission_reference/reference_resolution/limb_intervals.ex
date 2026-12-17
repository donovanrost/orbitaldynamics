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

  def moving_intervals(refinement, asset, phase, cache) do
    lookup = refinement.limb_lookup
    origin = cache.phase_checks.origin
    a = origin + phase["starts_after_s"]
    b = origin + phase["ends_after_s"]
    finest = Enum.min(cache.path.policy.sample_steps_s)

    for rule <- cache.path.policy.assets[asset.id].rules,
        %{module: Angular, session: %{kind: "body_limb"} = s} <- [
          cache.path.sessions[{asset.id, rule.id}]
        ],
        b - a > finest,
        is_nil(phase["source_phase"]),
        phase["angular_velocity_inertial_deg_s"] != [0, 0, 0] or
          phase["angular_acceleration_inertial_deg_s2"] != [0, 0, 0],
        is_function(lookup, 3) and Function.info(lookup, :module) == {:module, RefinedScreen},
        Orbital.Astro.Environment.Provider.covers_span?(s.scene, a, b),
        cells = lookup.(refinement.state_at, s.scene, {:moving_cells, asset.id}),
        is_binary(cells),
        ranges = intervals(cells, phase, origin, s, finest, a, b),
        ranges != [],
        into: %{},
        do: {rule.id, {a, b, ranges}}
  end

  @cell_bytes 48
  defp cell(cells, i) do
    <<a::float-native, b::float-native, x::float-native, y::float-native, z::float-native,
      d::float-native>> =
      binary_part(cells, i * @cell_bytes, @cell_bytes)

    {a, b, {x, y, z}, d}
  end

  # Only intersecting cells are visited. A cell ending at a boundary
  # includes the right anchor, just as in the fixed standby enclosure.
  defp lower_bound(_, _, i, i), do: i

  defp lower_bound(cells, t, i, j) do
    m = div(i + j, 2)

    if elem(cell(cells, m), 1) <= t,
      do: lower_bound(cells, t, m + 1, j),
      else: lower_bound(cells, t, i, m)
  end

  def intervals(cells, phase, origin, s, finest, a, b) do
    count = div(byte_size(cells), @cell_bytes)
    first = lower_bound(cells, a, 0, count)
    last = lower_bound(cells, b, first, count)

    for i <- first..min(last, count - 1)//1,
        {left, right, center, d} = cell(cells, i),
        lo = max(left, a),
        hi = min(right, b),
        hi - lo >= finest,
        span <- certify(phase, origin, s, finest, {lo, hi, center, d}, 3),
        do: span
  end

  defp certify(phase, origin, s, finest, {a, b, c, d} = cell, depth) do
    case Clearance.swept_range(phase, origin, s.axis, cell, s.scene.body.equatorial_radius_km) do
      {lo, hi} when lo > s.low and hi < s.high ->
        [{a, b}]

      {_, _} when depth > 0 and b - a >= 2 * finest ->
        mid = a + (b - a) / 2

        if mid - a >= finest and b - mid >= finest do
          certify(phase, origin, s, finest, {a, mid, c, d}, depth - 1) ++
            certify(phase, origin, s, finest, {mid, b, c, d}, depth - 1)
        else
          []
        end

      _ ->
        []
    end
  end
end
