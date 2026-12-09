defmodule Orbital.MissionAnalysis.Motion.Cone do
  @moduledoc "Angular extrema along a generated fixed-axis phase, in degrees."
  alias Orbital.Foundation.Quaternion, as: Q
  alias Orbital.Foundation.Vector3, as: V
  alias Orbital.MissionAnalysis.Motion
  @rad :math.pi() / 180
  @turn 2 * :math.pi()

  def extrema(phase, origin, body_axis, ref) do
    a = phase["starts_after_s"]
    b = phase["ends_after_s"]
    start = Motion.kinematics_at_phase(phase, origin, origin + a)
    stop = Motion.kinematics_at_phase(phase, origin, origin + b)
    axis = Q.rotate(start.quaternion, body_axis)

    # Only monotone fixed-axis phases admit this angular interval. Serialized
    # third-party phases may reverse direction or change axis.
    w = start.angular_velocity_deg_s
    u = stop.angular_velocity_deg_s

    if V.dot(w, u) < -1.0e-14 or V.norm(V.cross(w, u)) > 1.0e-12 * max(1, V.norm(w) * V.norm(u)) do
      :unknown
    else
      arc(axis, ref, w, u, b - a, Q.rotate(stop.quaternion, body_axis))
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
