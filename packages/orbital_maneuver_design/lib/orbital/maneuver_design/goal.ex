defmodule Orbital.ManeuverDesign.Goal do
  @moduledoc """
  A scalar observable and its Cartesian gradient in km and km/s. A custom
  observable is specified as {module, argument} and implements this callback.
  """
  @callback value_gradient(Orbital.Foundation.StateVector.t(), term(), number()) ::
              {:ok, number(), [number()]} | {:error, term()}

  alias Orbital.Foundation.Vector3
  @angles [:longitude, :u, :inclination, :raan]
  def angular?(quantity), do: quantity in @angles
  def averageable?({:projected_e, phase}), do: Orbital.Foundation.Arguments.finite_number?(phase)
  def averageable?(quantity), do: quantity in [:a, :ex, :ey, :hx, :hy]

  def residual(value, target, angular) do
    d = value - target

    if angular do
      angle = :math.atan2(:math.sin(d), :math.cos(d))
      if angle == -:math.pi(), do: :math.pi(), else: angle
    else
      d
    end
  end

  @doc "Evaluates an observable without forming the six-column Cartesian Jacobian."
  def value(state, :a, mu) do
    radius = Vector3.norm(state.position_km)
    speed2 = Vector3.dot(state.velocity_km_s, state.velocity_km_s)

    if radius > 0 and 2 * mu > radius * speed2,
      do: {:ok, 1 / (2 / radius - speed2 / mu)},
      else: {:error, :unbound_orbit}
  end

  def value(state, {:projected_e, phase}, mu) when is_number(phase) do
    with {:ok, ex} <- value(state, :ex, mu),
         {:ok, ey} <- value(state, :ey, mu),
         do: {:ok, ex * :math.cos(phase) + ey * :math.sin(phase)}
  end

  def value(state, {module, argument}, mu) do
    with {:ok, value, _} <- module.value_gradient(state, argument, mu), do: {:ok, value}
  end

  def value(state, quantity, mu) do
    zero = {0, 0, 0}
    {v, _} = observe(quantity, {state.position_km, zero}, {state.velocity_km_s, zero}, mu)
    {:ok, v}
  catch
    {:domain, reason} -> {:error, reason}
  end

  def value_gradient(state, {:projected_e, phase}, mu) when is_number(phase) do
    c = :math.cos(phase)
    s = :math.sin(phase)

    with {:ok, x, dx} <- value_gradient(state, :ex, mu),
         {:ok, y, dy} <- value_gradient(state, :ey, mu),
         do: {:ok, c * x + s * y, Enum.zip_with(dx, dy, &(c * &1 + s * &2))}
  end

  def value_gradient(state, {module, argument}, mu),
    do: module.value_gradient(state, argument, mu)

  def value_gradient(state, quantity, mu) do
    r = state.position_km
    v = state.velocity_km_s
    # Push six Cartesian basis perturbations through the same vector equations.
    axes = [{1, 0, 0}, {0, 1, 0}, {0, 0, 1}]
    zero = {0, 0, 0}
    seeds = Enum.map(axes, &{&1, zero}) ++ Enum.map(axes, &{zero, &1})
    results = Enum.map(seeds, fn {dr, dv} -> observe(quantity, {r, dr}, {v, dv}, mu) end)
    {value, _} = hd(results)
    {:ok, value, Enum.map(results, &elem(&1, 1))}
  catch
    {:domain, reason} -> {:error, reason}
  end

  defp observe(q, r, v, _) when q in [:x, :y, :z, :vx, :vy, :vz] do
    i = Enum.find_index([:x, :y, :z, :vx, :vy, :vz], &(&1 == q))
    comp(if(i < 3, do: r, else: v), rem(i, 3))
  end

  defp observe(:radius, r, _, _), do: norm(r)

  defp observe(:a, r, v, mu) do
    reciprocal = sub(divide({2, 0}, norm(r)), divide(dot(v, v), {mu, 0}))
    if elem(reciprocal, 0) <= 0, do: throw({:domain, :unbound_orbit})
    divide({1, 0}, reciprocal)
  end

  defp observe(q, r, v, mu) do
    h = cross(r, v)
    w = unit(h)
    {wx, wy, wz} = {comp(w, 0), comp(w, 1), comp(w, 2)}

    if q in [:u, :raan, :inclination] do
      node = cross({{0, 0, 1}, {0, 0, 0}}, w)
      if Vector3.norm(elem(node, 0)) < 1.0e-12, do: throw({:domain, {:singular_goal, q}})

      case q do
        :inclination -> atan(norm(node), wz)
        :raan -> atan(comp(node, 1), comp(node, 0))
        :u -> atan(dot(r, cross(w, node)), dot(r, node))
      end
    else
      den = add({1, 0}, wz)
      if elem(den, 0) < 1.0e-12, do: throw({:domain, {:singular_goal, q}})
      hx = divide(sub({0, 0}, wy), den)
      hy = divide(wx, den)
      f = vector([sub({1, 0}, mul(wx, hy)), mul(wx, hx), sub({0, 0}, wx)])
      g = vector([mul(wx, hx), add({1, 0}, mul(wy, hx)), sub({0, 0}, wy)])

      case q do
        :hx ->
          hx

        :hy ->
          hy

        :longitude ->
          atan(dot(r, g), dot(r, f))

        component when component in [:ex, :ey] ->
          eccentricity = vsub(scale(cross(v, h), {1 / mu, 0}), unit(r))
          dot(eccentricity, if(q == :ex, do: f, else: g))

        _ ->
          throw({:domain, {:unknown_goal, q}})
      end
    end
  end

  defp vector(pairs),
    do: pairs |> Enum.unzip() |> then(fn {a, b} -> {List.to_tuple(a), List.to_tuple(b)} end)

  defp comp({v, d}, i), do: {elem(v, i), elem(d, i)}
  defp add({a, b}, {c, d}), do: {a + c, b + d}
  defp sub({a, b}, {c, d}), do: {a - c, b - d}
  defp mul({a, b}, {c, d}), do: {a * c, b * c + a * d}
  defp divide({a, b}, {c, d}), do: {a / c, (b - a / c * d) / c}
  defp dot({a, b}, {c, d}), do: {Vector3.dot(a, c), Vector3.dot(b, c) + Vector3.dot(a, d)}

  defp cross({a, b}, {c, d}),
    do: {Vector3.cross(a, c), Vector3.add(Vector3.cross(b, c), Vector3.cross(a, d))}

  defp vsub({a, b}, {c, d}), do: {Vector3.subtract(a, c), Vector3.subtract(b, d)}

  defp scale({a, b}, {c, d}),
    do: {Vector3.scale(a, c), Vector3.add(Vector3.scale(b, c), Vector3.scale(a, d))}

  defp norm({a, b}) do
    n = Vector3.norm(a)
    if n == 0, do: throw({:domain, :degenerate_state})
    {n, Vector3.dot(a, b) / n}
  end

  defp unit(v), do: scale(v, divide({1, 0}, norm(v)))
  defp atan({y, dy}, {x, dx}), do: {:math.atan2(y, x), (x * dy - y * dx) / (x * x + y * y)}
end
