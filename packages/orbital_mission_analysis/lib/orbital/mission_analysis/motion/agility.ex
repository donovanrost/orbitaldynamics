defmodule Orbital.MissionAnalysis.Motion.Agility do
  @moduledoc "Nominal fixed-axis agility of an orthonormal wheel triad at zero total momentum and zero external torque."
  alias Orbital.Foundation.Vector3, as: V
  @deg 180 / :math.pi()

  def new(hardware) do
    {jx, jy, jz} = hardware.inertia

    rows =
      for {{x, y, z}, i} <- Enum.with_index(hardware.axes) do
        {{x * jx, y * jy, z * jz},
         @deg * elem(hardware.capacity, i) * (1 - hardware.momentum_headroom_fraction),
         @deg * elem(hardware.motor, i) * (1 - hardware.torque_headroom_fraction),
         "wheel_momentum:#{i + 1}", "motor_torque:#{i + 1}"}
      end

    %{
      rows: rows,
      momentum_headroom_fraction: hardware.momentum_headroom_fraction,
      torque_headroom_fraction: hardware.torque_headroom_fraction
    }
  end

  def limits_for_axis(model, axis, rate, accel) do
    Enum.reduce(model.rows, {rate, accel, "declared_rate_cap", "declared_accel_cap"}, fn {row, h,
                                                                                          u,
                                                                                          wheel_h,
                                                                                          wheel_u},
                                                                                         {v, a,
                                                                                          vh, au} ->
      c = abs(V.dot(row, axis))
      # Comparing products first also avoids dividing by a vanishing projection.
      {v, vh} = if v * c > h, do: {h / c, wheel_h}, else: {v, vh}
      {a, au} = if a * c > u, do: {u / c, wheel_u}, else: {a, au}
      {v, a, vh, au}
    end)
  end
end
