defmodule Orbital.MissionAnalysis.Motion.Cone do
  @moduledoc "Angular extrema along a generated fixed-axis phase, in degrees."
  alias Orbital.Foundation.Quaternion, as: Q
  alias Orbital.Foundation.Vector3, as: V
  alias Orbital.MissionAnalysis.Motion
  @rad :math.pi() / 180
  @turn 2 * :math.pi()

  def extrema(phase, origin, body_axis, ref) do
    extrema(
      phase,
      origin,
      body_axis,
      ref,
      origin + phase["starts_after_s"],
      origin + phase["ends_after_s"]
    )
  end

  @doc "Extrema on a closed epoch interval, preserving the phase's original clock."
  def extrema(phase, origin, body_axis, ref, a, b) do
    {source, first} = Motion.phase_clock(phase, origin, a)
    {^source, last} = Motion.phase_clock(phase, origin, b)
    start = Motion.phase_at(source, first)
    stop = Motion.phase_at(source, last)
    axis = Q.rotate(start.quaternion, body_axis)

    # Only monotone fixed-axis phases admit this angular interval. Serialized
    # third-party phases may reverse direction or change axis.
    w = start.angular_velocity_deg_s
    u = stop.angular_velocity_deg_s

    duration = last - first
    # Bound off-axis travel in degrees, including the original motion before a clipped phase.
    source_duration = source["ends_after_s"] - source["starts_after_s"]
    initial = List.to_tuple(source["angular_velocity_inertial_deg_s"])
    acceleration = List.to_tuple(source["angular_acceleration_inertial_deg_s2"])
    speed = V.norm(initial)

    off_axis =
      if speed == 0, do: 0.0, else: V.norm(V.cross(V.scale(initial, 1 / speed), acceleration))

    if duration <= 0 or V.dot(w, u) < 0 or off_axis * source_duration * source_duration > 1.0e-11 or
         (speed + V.norm(acceleration) * source_duration) * source_duration > 1.0e5 do
      :unknown
    else
      arc(axis, ref, w, u, duration, Q.rotate(stop.quaternion, body_axis))
    end
  end

  defp arc(axis, ref, w, u, duration, last_axis) do
    travel =
      V.scale(
        V.add(w, u),
        duration * @rad / 2
      )

    sweep = V.norm(travel)
    first = angle(axis, ref)

    if sweep == 0 do
      {first, first}
    else
      k = V.scale(travel, 1 / sweep)
      parallel = V.scale(k, V.dot(k, axis))
      cosine = V.subtract(axis, parallel)
      sine = V.cross(k, axis)
      peak = :math.atan2(V.dot(ref, sine), V.dot(ref, cosine))
      last = angle(last_axis, ref)

      Enum.reduce([peak, peak + :math.pi()], {min(first, last), max(first, last)}, fn raw,
                                                                                      {lo, hi} ->
        phi = if raw < 0, do: raw + @turn, else: raw

        if phi <= sweep do
          v =
            V.add(parallel, V.add(V.scale(cosine, :math.cos(phi)), V.scale(sine, :math.sin(phi))))

          x = angle(v, ref)
          {min(lo, x), max(hi, x)}
        else
          {lo, hi}
        end
      end)
    end
  end

  defp angle(a, b), do: :math.atan2(V.norm(V.cross(a, b)), V.dot(a, b)) / @rad
end
