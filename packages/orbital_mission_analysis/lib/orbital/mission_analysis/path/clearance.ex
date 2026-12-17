defmodule Orbital.MissionAnalysis.Path.Clearance do
  @moduledoc """
  Geometry shared by interval proofs of body-limb and reflected-beam path checks.

  `terminal_hold/1` finds the fixed-orientation hold that ends a motion plan.
  `clearance_range/4` bounds the angle between a body-fixed axis and the apparent limb of a
  central body, given a ball that contains the body's centre.
  """
  alias Orbital.MissionAnalysis.Motion
  alias Orbital.Foundation.Quaternion
  alias Orbital.Astro.SphericalScene
  alias Orbital.Foundation.Vector3, as: V

  @doc "The last non-empty phase as `{start_s, stop_s, quaternion}` when it holds one fixed orientation, else nil."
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

  @doc "Conservative limb clearance over a swept axis and a spacecraft position ball."
  def swept_range(phase, origin, axis, {a, b, center, d}, radius) do
    r = V.norm(center)

    with true <- r - d > radius,
         nadir = V.scale(center, -1.0 / r),
         {lo, hi} <- Motion.Cone.extrema(phase, origin, axis, nadir, a, b) do
      spread = :math.asin(d / r)

      {lo - SphericalScene.degrees(spread + :math.asin(radius / (r - d))) - 1.0e-8,
       hi + SphericalScene.degrees(spread - :math.asin(radius / (r + d))) + 1.0e-8}
    else
      _ -> :unknown
    end
  end
end
