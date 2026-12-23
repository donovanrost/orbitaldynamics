defmodule Orbital.Attitude.IdlePose do
  @moduledoc """
  Construct a fixed inertial pose for a body-mounted panel with a limb clearance
  requirement on the same axis. The sampled orbit envelope guides the design;
  the normal path and battery checks assess the resulting motion.
  """
  alias Orbital.Foundation.{Arguments, Quaternion}
  alias Orbital.Foundation.Vector3, as: V

  @rad :math.pi() / 180

  def resolve!(states, radius, sun, panel_body, roll_body, roll_inertial, minimum, margin) do
    Arguments.number!(minimum, "minimum limb clearance", -90, 90)
    Arguments.number!(margin, "idle pose design margin", 0, 90)

    samples =
      Enum.map(states, fn state ->
        r = state.position_km
        normal = Arguments.unit!(V.cross(r, state.velocity_km_s), "orbital angular momentum")
        {V.norm(r), normal}
      end)

    if samples == [], do: raise(ArgumentError, "idle pose requires a sampled orbit")
    {_, first} = hd(samples)
    {_, last} = List.last(samples)
    middle = Arguments.unit!(V.add(first, last), "mid-arc normal")
    {near, far} = Enum.min_max(Enum.map(samples, &elem(&1, 0)))
    unless near > radius and radius > 0, do: raise(ArgumentError, "orbit intersects limb sphere")
    spread = Enum.reduce(samples, 0.0, fn {_, n}, acc -> max(acc, angle(middle, n)) end)
    sun = Arguments.unit!(sun, "Sun direction")
    normal = if V.dot(sun, middle) < 0, do: V.scale(middle, -1), else: middle
    limb = :math.asin(radius / near) / @rad
    cone = 90 - limb - minimum - margin - spread
    if cone < 0, do: raise(ArgumentError, "no idle cone at the requested limb margin")

    tilt = min(angle(normal, sun), cone)
    tangent = V.subtract(sun, V.scale(normal, V.dot(sun, normal)))

    panel =
      if V.norm(tangent) < 1.0e-12 do
        normal
      else
        V.add(
          V.scale(normal, :math.cos(tilt * @rad)),
          V.scale(tangent, :math.sin(tilt * @rad) / V.norm(tangent))
        )
      end

    body =
      case Orbital.Attitude.Alignment.from_direction(panel_body, roll_body) do
        {:ok, q} -> q
        _ -> raise ArgumentError, "idle roll axis must be independent of panel axis"
      end

    {inertial, reference} =
      case Orbital.Attitude.Alignment.from_direction(panel, roll_inertial) do
        {:unknown, :roll_reference_singular} ->
          fallback = Enum.min_by([{1, 0, 0}, {0, 1, 0}, {0, 0, 1}], &abs(V.dot(panel, &1)))
          {:ok, q} = Orbital.Attitude.Alignment.from_direction(panel, fallback)
          {q, fallback}

        {:ok, q} ->
          {q, Arguments.unit!(roll_inertial, "roll reference")}
      end

    pose = Quaternion.multiply(inertial, Quaternion.inverse(body))

    evidence = %{
      "strategy" => "limb_constrained_sun_biased_fixed_inertial",
      "sun_direction" => Tuple.to_list(sun),
      "panel_axis_body" => Tuple.to_list(Arguments.unit!(panel_body, "panel axis")),
      "roll_axis_body" => Tuple.to_list(Arguments.unit!(roll_body, "roll axis")),
      "roll_reference_inertial" =>
        Tuple.to_list(Arguments.unit!(roll_inertial, "roll reference")),
      "resolved_roll_reference_inertial" => Tuple.to_list(reference),
      "sunward_mid_arc_normal" => Tuple.to_list(normal),
      "sample_count" => length(samples),
      "normal_spread_deg" => spread,
      "limb_radius_range_deg" => [:math.asin(radius / far) / @rad, limb],
      "minimum_clearance_deg" => minimum,
      "design_margin_deg" => margin,
      "tilt_deg" => tilt,
      "panel_axis_inertial" => Tuple.to_list(panel),
      "reference_incidence_cosine" => V.dot(panel, sun)
    }

    {pose, evidence}
  end

  defp angle(a, b), do: :math.atan2(V.norm(V.cross(a, b)), V.dot(a, b)) / @rad
end
