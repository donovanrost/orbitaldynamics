defmodule Orbital.Conjunction.Kepler do
  @moduledoc false
  # Universal-variable two-body propagation. Differentiate Kepler's equation
  # implicitly to obtain only the three position rows of the Cartesian STM.
  alias Orbital.Foundation.{CentralBody, Epoch, Matrix, Vector3}
  @mu CentralBody.earth().mu_km3_s2
  @root :math.sqrt(@mu)

  @c2 [
    -4.779477332387385e-14,
    1.1470745597729725e-11,
    -2.08767569878681e-09,
    2.755731922398589e-07,
    -2.48015873015873e-05,
    0.001388888888888889,
    -0.041666666666666664,
    0.5
  ]
  @c3 [
    -2.8114572543455206e-15,
    7.647163731819816e-13,
    -1.6059043836821613e-10,
    2.505210838544172e-08,
    -2.7557319223985893e-06,
    0.0001984126984126984,
    -0.008333333333333333,
    0.16666666666666666
  ]

  def prepare(s, cov) do
    r = s.position_km
    v = s.velocity_km_s
    radius = Vector3.norm(r)
    alpha = 2 / radius - Vector3.dot(v, v) / @mu
    sigma = Vector3.dot(r, v) / @root
    dr = Tuple.to_list(Vector3.scale(r, 1 / radius)) ++ [0, 0, 0]
    ds = Tuple.to_list(Vector3.scale(v, 1 / @root)) ++ Tuple.to_list(Vector3.scale(r, 1 / @root))

    da =
      Tuple.to_list(Vector3.scale(r, -2 / radius ** 3)) ++
        Tuple.to_list(Vector3.scale(v, -2 / @mu))

    %{
      state: s,
      r: radius,
      alpha: alpha,
      sigma: sigma,
      beta: 1 - alpha * radius,
      gradients: Enum.zip([dr, ds, da]),
      cov_columns: Matrix.transpose(cov)
    }
  end

  def at(k, t) do
    with {:ok, _chi, {u1, u2, u3, a2, a3}, radius} <-
           anomaly(
             k,
             @root * t,
             if(k.alpha > 0, do: @root * t * k.alpha, else: @root * t / k.r),
             50
           ) do
      s = k.state
      f = 1 - u2 / k.r
      g = t - u3 / @root
      pos = combine(s.position_km, f, s.velocity_km_s, g)
      vel = combine(s.position_km, -@root * u1 / (k.r * radius), s.velocity_km_s, 1 - u2 / radius)
      dfa = k.sigma * a2 + k.beta * a3 - k.r * u3

      coeffs =
        Enum.map(k.gradients, fn {dr, ds, da} ->
          dx = -(u1 * dr + u2 * ds + dfa * da) / radius
          {u2 * dr / (k.r * k.r) - (u1 * dx + a2 * da) / k.r, -(u2 * dx + a3 * da) / @root}
        end)

      {rx, ry, rz} = s.position_km
      {vx, vy, vz} = s.velocity_km_s
      x = stm_row(rx, vx, coeffs, {f, 0, 0, g, 0, 0})
      y = stm_row(ry, vy, coeffs, {0, f, 0, 0, g, 0})
      z = stm_row(rz, vz, coeffs, {0, 0, f, 0, 0, g})
      # Only the lower triangle of the position block is consumed.
      px = Enum.map(k.cov_columns, &dot6(x, &1))
      py = Enum.map(k.cov_columns, &dot6(y, &1))
      pz = Enum.map(k.cov_columns, &dot6(z, &1))
      a = dot6(px, x)
      b = dot6(py, x)
      c = dot6(py, y)
      d = dot6(pz, x)
      e = dot6(pz, y)
      h = dot6(pz, z)

      {:ok,
       {%{s | position_km: pos, velocity_km_s: vel, epoch: Epoch.add(s.epoch, t)},
        {:inertial, {{a, b, d}, {b, c, e}, {d, e, h}}}}}
    end
  rescue
    ArithmeticError -> {:error, :propagation_failed}
  end

  # The STM and covariance have six columns. Keep Matrix.dot's initial
  # value and summation order while avoiding a recursive walk per product.
  defp dot6([a, b, c, d, e, f], [u, v, w, x, y, z]) do
    0.0 + a * u + b * v + c * w + d * x + e * y + f * z
  end

  defp stm_row(
         r,
         v,
         [{df1, dg1}, {df2, dg2}, {df3, dg3}, {df4, dg4}, {df5, dg5}, {df6, dg6}],
         {a, b, c, d, e, f}
       ) do
    [
      r * df1 + v * dg1 + a,
      r * df2 + v * dg2 + b,
      r * df3 + v * dg3 + c,
      r * df4 + v * dg4 + d,
      r * df5 + v * dg5 + e,
      r * df6 + v * dg6 + f
    ]
  end

  defp combine(a, f, b, g), do: Vector3.add(Vector3.scale(a, f), Vector3.scale(b, g))
  defp anomaly(_, _, _, 0), do: {:error, :propagation_failed}

  defp anomaly(k, time, x, left) do
    {u1, u2, u3, _, _} = u = functions(x, k.alpha)
    radius = k.r + k.sigma * u1 + k.beta * u2
    dx = (k.r * x + k.sigma * u2 + k.beta * u3 - time) / radius

    if abs(dx) <= 5.0e-15 * max(1, abs(x)),
      do: {:ok, x, u, radius},
      else: anomaly(k, time, x - dx, left - 1)
  end

  defp functions(x, a) do
    z = a * x * x

    if abs(z) < 0.1 do
      # Horner series of C2,C3 and their derivatives avoids cancellation at zero.
      {c2, d2} = poly(z, @c2)
      {c3, d3} = poly(z, @c3)
      {x * (1 - z * c3), x * x * c2, x ** 3 * c3, x ** 4 * d2, x ** 5 * d3}
    else
      y = :math.sqrt(abs(z))

      {u1, u2} =
        if z > 0 do
          {x * :math.sin(y) / y, 2 * :math.sin(y / 2) ** 2 / a}
        else
          {x * :math.sinh(y) / y, -2 * :math.sinh(y / 2) ** 2 / a}
        end

      u3 = (x - u1) / a
      {u1, u2, u3, (x * u1 - 2 * u2) / (2 * a), (x * u2 - 3 * u3) / (2 * a)}
    end
  end

  defp poly(z, cs), do: Enum.reduce(cs, {0.0, 0.0}, fn c, {p, d} -> {c + z * p, p + z * d} end)
end
