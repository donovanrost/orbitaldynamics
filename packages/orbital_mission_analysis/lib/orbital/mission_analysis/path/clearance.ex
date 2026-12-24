defmodule Orbital.MissionAnalysis.Path.Clearance do
  @moduledoc """
  Geometry shared by interval proofs of body-limb and reflected-beam path checks.

  `terminal_hold/1` finds the fixed-orientation hold that ends a motion plan.
  `clearance_range/4` bounds the angle between a body-fixed axis and the apparent limb of a
  central body, given a ball that contains the body's centre.
  """
  alias Orbital.Attitude.Motion
  alias Orbital.Foundation.Quaternion
  alias Orbital.Astro.Environment.{Moon, Shadow}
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

  @pad 1.0e-8

  @doc """
  Limits in degrees for a frozen-reference sweep. Returns the outer clearance
  range and the opposite bounds at the two attained frozen extrema. Only the
  latter pair can refute an envelope at an unspecified instant.
  """
  def limits({lo, hi}, spread, {small, large}, pad) do
    {lo - spread - large - pad, hi + spread - small + pad, lo + spread - small + pad,
     hi - spread - large - pad}
  end

  @doc "Reference direction, cone half-angle and semi-diameter range (radians) for a relative position ball in km."
  def disc(relative, d, radius) when d >= 0 and radius > 0 do
    r = V.norm(relative)

    if r - d > radius do
      {V.scale(relative, 1 / r), asin_bound(d / r, 1),
       {asin_bound(radius / (r + d), -1), asin_bound(radius / (r - d), 1)}}
    else
      :unknown
    end
  end

  # The angular pad absorbs ordinary rounding. Near unity asin becomes
  # ill-conditioned, so expand its argument before taking the angle too.
  defp asin_bound(x, sign) when x > 0.999999, do: :math.asin(min(1.0, x + sign * 4.0e-15))
  defp asin_bound(x, _), do: :math.asin(x)

  defp reference(%{kind: "body_limb", scene: scene}, {_, _, c, d}),
    do: disc(V.scale(c, -1), d, scene.body.equatorial_radius_km)

  defp reference(%{kind: "moon_limb", scene: scene}, {a, b, c, d}) do
    with true <- V.norm(c) - d > scene.body.equatorial_radius_km,
         {:ok, m, reach} <- Moon.enclosure(scene.moon, a, b) do
      disc(V.subtract(m, c), d + reach, Shadow.moon_radius_km())
    else
      _ -> :unknown
    end
  end

  @doc "Enclose a moving apparent disc over contiguous trajectory cells."
  def cone_bound(cells, s, a, b) do
    rows = intersecting(cells, a, b)
    # Enclose the union about the first direction using the spherical triangle inequality.
    result =
      Enum.reduce_while(rows, {a, nil, 180.0, 0.0, 0.0}, fn {left, right, _, _} = cell,
                                                            {until, u, lo, hi, drift} ->
        case reference(s, cell) do
          {v, d, {small, large}} when left <= until ->
            center = u || v
            angle = :math.atan2(V.norm(V.cross(center, v)), V.dot(center, v))
            {:cont, {right, center, min(lo, small), max(hi, large), max(drift, d + angle)}}

          _ ->
            {:halt, :unknown}
        end
      end)

    case result do
      {last, u, lo, hi, d} when last >= b and not is_nil(u) ->
        k = 180 / :math.pi()
        {:ok, u, lo * k, hi * k, d * k}

      _ ->
        :unknown
    end
  end

  def clearance_range(axis, center, d, radius),
    do: fixed(axis, disc(V.scale(center, -1), d, radius))

  @doc "Clearance range for an inertial axis throughout a spacecraft cell, or nil."
  def fixed_range(axis, session, cell), do: fixed(axis, reference(session, cell))

  defp fixed(_, :unknown), do: nil

  defp fixed(axis, {u, spread, radii}) do
    angle = :math.atan2(V.norm(V.cross(axis, u)), V.dot(axis, u))
    {lo, hi, _, _} = limits({angle, angle}, spread, radii, 0.0)
    {SphericalScene.degrees(lo) - @pad, SphericalScene.degrees(hi) + @pad}
  end

  # For a nonnegative minimum and no upper restriction, inflating the
  # sphere by the position uncertainty gives a tighter tangent-ray test.
  defp inflated_minimum(axis, c, d, radius) do
    r = V.norm(c)

    if r > radius + d do
      angle = :math.atan2(V.norm(V.cross(axis, c)), -V.dot(axis, c))
      SphericalScene.degrees(angle - asin_bound((radius + d) / r, 1))
    end
  end

  @doc """
  Assess a generated fixed-axis phase against a prepared limb session.
  Cells are ordered closed {start_s, stop_s, centre_km, reach_km} spacecraft
  balls in scene coordinates, or the equivalent packed native float rows.
  Returns supported spans and a whole-phase decision. A gap prevents a
  support proof. One attained violating extremum suffices for refutation.
  The step limits subdivision only, never the validity of a short span.
  """
  def sweep(cells, phase, origin, s, step) when step > 0 do
    a = origin + phase["starts_after_s"]
    b = origin + phase["ends_after_s"]

    spans =
      for {left, right, c, d} <- intersecting(cells, a, b),
          is_tuple(c) and is_number(d) and d >= 0,
          lo = max(left, a),
          hi = min(right, b),
          lo < hi,
          span <- certify(phase, origin, s, step, {lo, hi, c, d}, 3),
          do: span

    ranges = for {lo, hi} <- spans, do: {lo, hi}

    decision =
      case Enum.find(spans, &is_map/1) do
        nil ->
          through =
            Enum.reduce(ranges, a, fn {lo, hi}, t -> if lo <= t, do: max(t, hi), else: t end)

          if through == b and b > a, do: :supported, else: :sampled

        bounds ->
          {:violated, bounds}
      end

    {ranges, decision}
  end

  defp certify(phase, origin, s, step, {a, b, c, d} = cell, depth) do
    with {u, spread, {small, large}} <- reference(s, cell),
         {_, _} = angles <- Motion.Cone.extrema(phase, origin, s.axis, u, a, b) do
      {lo, hi, at_min, at_max} =
        limits(
          angles,
          SphericalScene.degrees(spread),
          {SphericalScene.degrees(small), SphericalScene.degrees(large)},
          @pad
        )

      cond do
        lo > s.low and hi < s.high ->
          [{a, b}]

        at_min < s.low or at_max > s.high ->
          [
            %{
              "reference" => s.kind,
              "starts_at_s" => a,
              "ends_at_s" => b,
              "minimum_upper_bound_deg" => at_min,
              "maximum_lower_bound_deg" => at_max,
              "minimum_angle_deg" => s.low,
              "maximum_angle_deg" => s.high
            }
          ]

        depth > 0 and b - a >= 2 * step ->
          mid = a + (b - a) / 2

          certify(phase, origin, s, step, {a, mid, c, d}, depth - 1) ++
            certify(phase, origin, s, step, {mid, b, c, d}, depth - 1)

        true ->
          []
      end
    else
      _ -> []
    end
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

  defp intersecting(cells, _, _) when is_list(cells), do: cells

  defp intersecting(cells, a, b) do
    count = div(byte_size(cells), @cell_bytes)
    first = lower_bound(cells, a, 0, count)
    last = lower_bound(cells, b, first, count)
    for i <- first..min(last, count - 1)//1, do: cell(cells, i)
  end

  @doc "Prove a fixed axis across a gap-free sequence of spacecraft balls. Returns nil if inconclusive."
  def hold(cells, start, stop, axis, s) do
    intersecting(cells, start, stop)
    |> Enum.reduce_while({start, 181.0, nil}, fn
      {a, b, _, _}, {t, _, _} = acc when b <= t or a >= stop ->
        {:cont, acc}

      {a, b, c, d}, {t, low, where} when a <= t and is_tuple(c) and is_number(d) and d >= 0 ->
        last = min(b, stop)

        case hold_minimum(axis, s, {t, last, c, d}) do
          x when is_number(x) and x > s.low ->
            if x < low, do: {:cont, {last, x, [t, last]}}, else: {:cont, {last, low, where}}

          _ ->
            {:halt, nil}
        end

      _, _ ->
        {:halt, nil}
    end)
    |> case do
      {through, low, interval} when through == stop and start < stop ->
        %{
          "method" =>
            if(s.kind == "moon_limb", do: "lunar_disc_enclosure", else: "inflated_limb_disc"),
          "lower_clearance_deg" => low,
          "limiting_interval_s" => interval,
          "minimum_angle_deg" => s.low
        }

      _ ->
        nil
    end
  end

  # Standby may reuse an orientation within 1e-9 degrees of the parked pose.
  @hold_pad 1.0e-7
  defp hold_minimum(axis, %{kind: "body_limb"} = s, {_, _, c, d}) do
    if s.low >= 0 and s.high >= 180 do
      if m = inflated_minimum(axis, c, d, s.scene.body.equatorial_radius_km), do: m - @hold_pad
    end
  end

  defp hold_minimum(axis, %{kind: "moon_limb"} = s, cell) do
    case fixed_range(axis, s, cell) do
      {lo, hi} when hi + @hold_pad < s.high -> lo - @hold_pad
      _ -> nil
    end
  end
end
