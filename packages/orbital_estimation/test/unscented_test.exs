defmodule Orbital.Estimation.UnscentedTest do
  use ExUnit.Case, async: true
  alias Orbital.Estimation.{Filter, Measurement, GNSS}
  alias Orbital.Estimation.Filter.Sigma
  alias Orbital.Foundation.{Matrix, Epoch, Frame, StateVector, Spacecraft}
  alias Orbital.Astro.Scenario

  defmodule Wrapped do
    def prepare({:masked, period, y}, ctx) do
      with {:ok, m} <- prepare({period, y}, ctx), do: {:ok, %{m | data: :masked}}
    end

    def prepare({period, y}, %{state: st}) do
      {:ok,
       %Measurement{
         epochs: [st.epoch],
         epoch: st.epoch,
         frame: st.frame,
         units: [:unit],
         type: :wrapped,
         observed: [y],
         periods: [period],
         covariance: [[0.01]]
       }}
    end

    def evaluate(m, states, _) do
      x = elem(states[m.epoch].position_km, 0)
      [period] = m.periods

      if m.data == :masked and x < -0.2,
        do: {:invalid, :below_mask},
        else: {:ok, %{predicted: [if(period, do: x - period * :math.floor(x / period), else: x)]}}
    end
  end

  test "nonlinear UT covariance and cross moment match the dense signed sums with cloned rows" do
    factor = [[0.9, 0], [0.3, 0.7], [0.9, 0]]
    x = [2.0, -1.0, 2.0]

    for {alpha, beta, kappa} <- [{1, 2, 0}, {0.5, 2, 0}, {0.3, 0.2, 2}] do
      w = Sigma.weights(factor, %{alpha: alpha, beta: beta, kappa: kappa})
      points = Sigma.points(x, factor, w)
      y = Enum.map(points, fn [a, b, c] -> [a * b + c, :math.sin(a - b)] end)
      {mean, odd, even} = Sigma.moments(y, w)
      tails = List.duplicate(0.5 / w.spread ** 2, 4)
      weights = [1 - Enum.sum(tails) | tails]
      expected = Matrix.mv(Matrix.transpose(y), weights)
      assert_close(mean, expected)
      [first | _] = weights
      wc = [first + 1 - alpha ** 2 + beta | tails]
      dy = Enum.map(y, &Matrix.sub(&1, expected))
      dx = Enum.map(points, &Matrix.sub(&1, x))
      weighted = Enum.zip_with(wc, dy, fn k, v -> Enum.map(v, &(&1 * k)) end)

      assert_close(
        Matrix.covariance(Matrix.join(odd, even)),
        Matrix.multiply(Matrix.transpose(dy), weighted)
      )

      assert_close(
        Matrix.multiply(factor, Matrix.transpose(odd)),
        Matrix.multiply(Matrix.transpose(dx), weighted)
      )
    end
  end

  defp assert_close(a, b) do
    for {lhs, rhs} <- Enum.zip(List.flatten(a), List.flatten(b)),
        do: assert_in_delta(lhs, rhs, 1.0e-12)
  end

  test "half-period outliers are gated and a wrap crossing gives the Euclidean posterior" do
    st =
      StateVector.new!({0, 6800, 0}, {0, 0, 7}, Epoch.new!(0, :tai), Frame.earth_inertial_j2000())

    s = Scenario.new!(:arc, Spacecraft.new!(:sat, 100), st, duration_s: 1, output_step_s: 1)

    {:ok, invalid} =
      Filter.run(s, [], [{Wrapped, {:masked, 360, 0}}],
        method: :unscented,
        covariance: GNSS.noise(0.5, 0.001)
      )

    assert [%{status: :invalid, reason: :sigma_point_invalid}] = invalid.residuals

    # Degree bearings and modulo range use the same prepared component chart.
    for period <- [360.0, 32.0] do
      run = fn p, y ->
        Filter.run(s, [], [{Wrapped, {p, y}}],
          method: :unscented,
          covariance: GNSS.noise(0.5, 0.001)
        )
      end

      assert {:ok, %{counts: %{edited: 1}}} = run.(period, period / 2)
      {:ok, wrapped} = run.(period, period - 0.25)
      {:ok, plain} = run.(nil, -0.25)
      assert_close(hd(wrapped.nodes).filtered, hd(plain.nodes).filtered)
      assert_close(wrapped.covariance, plain.covariance)
    end
  end

  test "filter options distinguish the two methods" do
    st =
      StateVector.new!({6800, 0, 0}, {0, 7, 0}, Epoch.new!(0, :tai), Frame.earth_inertial_j2000())

    s = Scenario.new!(:arc, Spacecraft.new!(:sat, 100), st, duration_s: 1, output_step_s: 1)

    assert {:error, :incompatible_filter_options} =
             Filter.run(s, [], [], method: :unscented, relinearize: :never)

    assert {:error, :incompatible_filter_options} = Filter.run(s, [], [], sigma_points: [])

    for opts <- [[alpha: 0], [beta: -1], [kappa: -1], :bad, [oops: 1]] do
      assert {:error, :invalid_sigma_points} =
               Filter.run(s, [], [], method: :unscented, sigma_points: opts)
    end
  end
end
