defmodule Orbital.Attitude.Wheels do
  @moduledoc "Rotor momentum and motor torque across an interval with midpoint external torque."
  alias Orbital.Attitude.Motion.{Allocation, Inertia}
  alias Orbital.Foundation.Arguments
  alias Orbital.Foundation.Quaternion, as: Q
  alias Orbital.Foundation.Vector3, as: V
  @rad :math.pi() / 180
  def interval(s, start, mid, stop, h0, external, dt) do
    w0 = body_rate(start)
    old = Allocation.body(s.axes, h0)
    body_h0 = V.add(Inertia.mul(s.inertia, w0), old)
    total0 = Q.rotate(Q.new!(start["quaternion_wxyz"]), body_h0)
    torque_i = Q.rotate(Q.new!(mid["quaternion_wxyz"]), external)
    total_mid = V.add(total0, V.scale(torque_i, dt / 2))
    total_end = V.add(total0, V.scale(torque_i, dt))
    wm = body_rate(mid)
    w1 = body_rate(stop)
    hm = rotor(s, mid, wm, total_mid, h0, old)
    h1 = rotor(s, stop, w1, total_end, h0, old)
    hs = [h0, hm, h1]

    torques =
      Enum.map(
        [
          {start, w0, old, 1},
          {mid, wm, Allocation.body(s.axes, hm), 1},
          {stop, w1, Allocation.body(s.axes, h1), -1}
        ],
        fn {p, w, rotor_body, side} ->
          a = body_accel(p)

          required =
            V.add(
              Inertia.mul(s.inertia, a),
              V.cross(w, V.add(Inertia.mul(s.inertia, w), rotor_body))
            )

          Allocation.torque(s.allocator, rotor_body, V.subtract(external, required), side)
        end
      )

    {hs, torques, total_end}
  end

  defp rotor(s, p, w, total, h0, old),
    do:
      Allocation.momentum(
        s.allocator,
        V.subtract(
          Q.rotate(Q.inverse(Q.new!(p["quaternion_wxyz"])), total),
          Inertia.mul(s.inertia, w)
        ),
        h0,
        old
      )

  defp body_rate(p),
    do:
      p["angular_velocity_inertial_deg_s"]
      |> Arguments.vector!("wheel body rate")
      |> V.scale(@rad)
      |> then(&Q.rotate(Q.inverse(Q.new!(p["quaternion_wxyz"])), &1))

  defp body_accel(p),
    do:
      p["angular_acceleration_inertial_deg_s2"]
      |> Arguments.vector!("wheel body acceleration")
      |> V.scale(@rad)
      |> then(&Q.rotate(Q.inverse(Q.new!(p["quaternion_wxyz"])), &1))
end
