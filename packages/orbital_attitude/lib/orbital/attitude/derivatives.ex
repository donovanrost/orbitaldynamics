defmodule Orbital.Attitude.Derivatives do
  @moduledoc "Cached epoch stencil shared by mission tracking and profile queries."
  alias Orbital.Foundation.{Quaternion, Vector3}
  def epochs(%{order: 2}, t, _, _), do: [t]
  def epochs(%{order: 1}, t, _, false), do: [t]
  def epochs(%{order: 0}, t, h, true), do: [t - 2 * h, t - h, t, t + h, t + 2 * h]
  def epochs(_, t, h, _), do: [t - h, t, t + h]

  def sample(%{order: 2, fixed: q}, t, _, true, cache, fetch) when is_tuple(q) do
    with {:ok, p, cache} <- fetch.(t, cache),
         do: {:ok, Map.put(p, :angular_acceleration_deg_s2, {0.0, 0.0, 0.0}), cache}
  end

  def sample(%{order: 2}, t, _, _, cache, fetch), do: fetch.(t, cache)

  def sample(law, t, h, accel, cache, fetch) when is_number(h) and h > 0 do
    times = epochs(law, t, h, accel)

    if ordered?(times) do
      with {:ok, rows, cache} <- collect(times, cache, fetch, []) do
        {:ok, derive(rows, times, accel), cache}
      end
    else
      {:unknown, :attitude_derivative_epoch_precision_exhausted, cache}
    end
  end

  defp ordered?([a, b | rest]), do: a < b and ordered?([b | rest])
  defp ordered?([_]), do: true
  defp collect([], cache, _, rows), do: {:ok, Enum.reverse(rows), cache}

  defp collect([t | ts], cache, fetch, rows) do
    with {:ok, row, cache} <- fetch.(t, cache), do: collect(ts, cache, fetch, [row | rows])
  end

  defp derive([p], _, false), do: p
  defp derive([a, p, b], [l, _, r], false), do: %{p | angular_velocity_deg_s: rate(a, b, r - l)}

  defp derive([a, p, b], [l, _, r], true),
    do:
      Map.put(
        p,
        :angular_acceleration_deg_s2,
        Vector3.scale(
          Vector3.subtract(b.angular_velocity_deg_s, a.angular_velocity_deg_s),
          1 / (r - l)
        )
      )

  defp derive([a, b, p, c, d], [l, m, t, n, r], true) do
    acc = Vector3.scale(Vector3.subtract(rate(p, d, r - t), rate(a, p, t - l)), 2 / (r - l))
    Map.put(%{p | angular_velocity_deg_s: rate(b, c, n - m)}, :angular_acceleration_deg_s2, acc)
  end

  defp rate(a, b, dt), do: Vector3.scale(Quaternion.delta(a.quaternion, b.quaternion), 1 / dt)
end
