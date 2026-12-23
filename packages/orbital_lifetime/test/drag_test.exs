defmodule Orbital.Lifetime.DragTest do
  use ExUnit.Case, async: true
  alias Orbital.Lifetime.{Drag, Orbit}
  alias Orbital.Astro.Environment.ExponentialAtmosphereProvider, as: Exponential
  import :math, only: [sqrt: 1, cos: 1, pi: 0, exp: 1]
  @b 0.012
  @rho 3.89e-12
  @height 60.0

  test "nonrotating exponential rates match the circular solution and independent scalar integrals" do
    {:ok, inputs, _} = Exponential.prepare_inputs([])
    {:ok, stage} = Exponential.stage_inputs(inputs, 0)

    for e <- [0.0, 0.0001, 0.02, 0.1, 0.2] do
      a = (Orbit.radius() + 400) / (1 - e)
      s = %{a: a, x: e, y: 0.0, node: 1.2, i: 0.85}

      {da, dx, dy, di, dn} =
        Drag.rates(s, @b, Exponential, %{inputs: stage}, Drag.nodes(s), 0.0, 0.0)

      if e == 0 do
        assert_in_delta da, -1000 * @b * @rho * sqrt(Orbit.mu() * a), 1.0e-16
        assert_in_delta dx, 0, 1.0e-20
      else
        {a_ref, e_ref} = scalar(a, e)
        assert_in_delta da / a_ref, 1, 1.0e-6
        assert_in_delta dx / e_ref, 1, 1.0e-6
      end

      assert_in_delta dy, 0, 1.0e-20
      assert di == 0 and dn == 0
    end
  end

  # Frey, Colombo & Lemmens (2019), orbit integrals in eccentric anomaly.
  # Composite Simpson on the symmetric half orbit, with density at perigee.
  defp scalar(a, e) do
    n = 4096

    {sa, se} =
      Enum.reduce(0..n, {0.0, 0.0}, fn k, {sa, se} ->
        c = cos(pi() * k / n)

        w =
          cond do
            k in [0, n] -> 1
            rem(k, 2) == 0 -> 2
            true -> 4
          end

        f = w * exp(-a * e * (1 - c) / @height) * sqrt((1 + e * c) / (1 - e * c))
        {sa + f * (1 + e * c), se + f * c}
      end)

    factor = -1000 * @b * @rho * sqrt(Orbit.mu() / a) / (3 * n)
    {factor * a * sa, factor * (1 - e * e) * se}
  end
end
