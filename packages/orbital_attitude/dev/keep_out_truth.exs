defmodule KeepOutTruth do
  @moduledoc "Independent scalar RK4 integration of inertial rates for the detour experiment."
  alias Orbital.Foundation.{Quaternion, Vector3}
  @k :math.pi() / 360

  def verify(plan, rules) do
    {_, _, _, m} =
      Enum.reduce(plan["phases"], {nil, nil, 0, 360.0}, fn p, {prior, rate, last, m} ->
        q = List.to_tuple(p["quaternion_wxyz"])
        w = List.to_tuple(p["angular_velocity_inertial_deg_s"])
        a = List.to_tuple(p["angular_acceleration_inertial_deg_s2"])
        dt = p["ends_after_s"] - p["starts_after_s"]
        if dt < 0 or abs(last - p["starts_after_s"]) > 1.0e-9, do: raise("clock discontinuity")

        if prior &&
             (Quaternion.distance_deg(q, prior) > 1.0e-9 or
                Vector3.norm(Vector3.subtract(w, rate)) > 1.0e-9),
           do: raise("kinematic discontinuity")

        final = Vector3.add(w, Vector3.scale(a, dt))
        n = max(1, ceil(dt * max(Vector3.norm(w), Vector3.norm(final)) / 0.05))
        t = plan["source_epoch_s"] + last
        h = dt / n
        m = min(m, margin(q, rules, t))

        {q, m} =
          Enum.reduce(1..n, {q, m}, fn i, {q, m} ->
            f = fn j -> Vector3.add(w, Vector3.scale(a, h * j)) end
            mid = f.(i - 0.5)
            k1 = slope(q, f.(i - 1))
            k2 = slope(add(q, k1, h / 2), mid)
            k3 = slope(add(q, k2, h / 2), mid)
            k4 = slope(add(q, k3, h), f.(i))
            next = q |> add(k1, h / 6) |> add(k2, h / 3) |> add(k3, h / 3) |> add(k4, h / 6)
            {next, min(m, margin(next, rules, t + i * h))}
          end)

        {q, final, p["ends_after_s"], m}
      end)

    if m < -1.0e-6, do: raise("negative sampled clearance #{m}")
    m
  end

  defp margin(q, rules, t) do
    Enum.reduce(rules, 360.0, fn c, m ->
      {v, radius} =
        if is_function(c.reference) do
          {:ok, u, r, r, _} = c.reference.({t, t})
          {u, r}
        else
          {c.reference, 0}
        end

      b = Quaternion.rotate(q, c.axis)

      angle =
        :math.atan2(Vector3.norm(Vector3.cross(b, v)), Vector3.dot(b, v)) * 180 / :math.pi() -
          radius

      min(m, min(angle - c.low, c.high - angle))
    end)
  end

  defp slope({w, x, y, z}, {a, b, c}) do
    {@k * (-a * x - b * y - c * z), @k * (a * w + b * z - c * y), @k * (b * w + c * x - a * z),
     @k * (c * w + a * y - b * x)}
  end

  defp add({w, x, y, z}, {a, b, c, d}, h), do: {w + h * a, x + h * b, y + h * c, z + h * d}
end
