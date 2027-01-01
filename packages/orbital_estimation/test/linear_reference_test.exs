defmodule Orbital.Estimation.LinearReferenceTest do
  use ExUnit.Case, async: true
  alias Orbital.{Estimation, Astro.Scenario}
  alias Orbital.Astro.Propagators.Numerical.Gravity
  alias Orbital.Foundation.{Epoch, Frame, Spacecraft, StateVector}
  alias Orbital.Estimation.Measurement

  defmodule Linear do
    @behaviour Measurement
    def prepare({a, c, y, sign}, ctx) do
      s = ctx.state
      center = Tuple.to_list(s.position_km) ++ Tuple.to_list(s.velocity_km_s)

      {:ok,
       %Measurement{
         epochs: [s.epoch],
         epoch: s.epoch,
         frame: s.frame,
         units: List.duplicate(:unit, length(y)),
         type: :linear,
         observed: y,
         covariance: c,
         parameters: %{bias: 0.0},
         data: {a, center, sign}
       }}
    end

    def evaluate(m, states, %{bias: bias}) do
      st = Map.fetch!(states, m.epoch)
      {a, center, sign} = m.data

      dx =
        Enum.zip_with(
          Tuple.to_list(st.position_km) ++ Tuple.to_list(st.velocity_km_s),
          center,
          &Kernel.-/2
        ) ++ [bias]

      y = Enum.map(a, fn row -> Enum.zip_with(row, dx, &Kernel.*/2) |> Enum.sum() end)

      {y, derivatives} =
        if sign == :jitter do
          {Enum.map(y, &(&1 + 0.1 * :math.sin(30 * &1))), a}
        else
          {y, Enum.map(a, fn row -> Enum.map(row, &(&1 * sign)) end)}
        end

      {:ok,
       %{
         predicted: y,
         state_partials: [{m.epoch, Enum.map(derivatives, &Enum.take(&1, 6))}],
         parameter_partials: %{bias: Enum.map(derivatives, &List.last/1)}
       }}
    end
  end

  # Independent dense normal-equation reference. Pivoted Gauss-Jordan elimination is
  # adequate for these deliberately well-conditioned, dimensionless test matrices.
  defp transpose(a), do: Enum.zip_with(a, & &1)

  defp product(a, b),
    do:
      for(r <- a, do: for(c <- transpose(b), do: Enum.zip_with(r, c, &Kernel.*/2) |> Enum.sum()))

  defp plus(a, b), do: Enum.zip_with(a, b, fn r, s -> Enum.zip_with(r, s, &Kernel.+/2) end)
  defp eye(n), do: for(i <- 1..n, do: for(j <- 1..n, do: if(i == j, do: 1.0, else: 0.0)))

  defp inverse(a) do
    n = length(a)
    aug = Enum.zip_with(a, eye(n), &Kernel.++/2)

    Enum.reduce(0..(n - 1), aug, fn j, rows ->
      pivot = Enum.max_by(j..(n - 1), fn i -> abs(Enum.at(Enum.at(rows, i), j)) end)
      src = Enum.at(rows, pivot)
      row = Enum.map(src, &(&1 / Enum.at(src, j)))

      rows
      |> List.replace_at(pivot, Enum.at(rows, j))
      |> Enum.with_index(fn
        _, ^j -> row
        r, _ -> Enum.zip_with(r, row, fn x, y -> x - Enum.at(r, j) * y end)
      end)
    end)
    |> Enum.map(&Enum.drop(&1, n))
  end

  defp random(m, n), do: for(_ <- 1..m, do: for(_ <- 1..n, do: :rand.uniform() - 0.5))

  defp covariance(n) do
    l = random(n, n)
    plus(eye(n), product(l, transpose(l)))
  end

  defp fixture do
    st =
      StateVector.new!(
        {6800.0, 0.0, 0.0},
        {0.0, 7.65, 0.0},
        Epoch.new!(0, :tai),
        Frame.earth_inertial_j2000()
      )

    Scenario.new!(:linear, Spacecraft.new!(:sat, 100), st, duration_s: 0, output_step_s: 1)
  end

  test "mixed dense designs, correlated prior and observations agree with independent GLS" do
    check_gls(9)
  end

  test "two full Householder folds and a Givens tail agree with independent GLS" do
    check_gls(14)
  end

  defp check_gls(groups) do
    :rand.seed(:exsss, {901, 52, 328})
    s = fixture()

    rows =
      for n <- List.duplicate([1, 3, 6], groups) |> List.flatten(),
          do: {random(n, 7), covariance(n), random(n, 1) |> List.flatten(), 1}

    c = covariance(7)
    offset = random(7, 1)

    base =
      Tuple.to_list(s.initial_state.position_km) ++
        Tuple.to_list(s.initial_state.velocity_km_s) ++ [0.0]

    mean = Enum.zip_with(base, List.flatten(offset), &Kernel.+/2)
    # Account for representing the physical a priori mean in binary64.
    offset = Enum.zip_with(mean, base, fn a, b -> [a - b] end)
    info = inverse(c)

    {normal, rhs} =
      Enum.reduce(rows, {info, product(info, offset)}, fn {a, r, y, 1}, {normal, rhs} ->
        atw = product(transpose(a), inverse(r))
        {plus(normal, product(atw, a)), plus(rhs, product(atw, Enum.map(y, &[&1])))}
      end)

    cov = inverse(normal)
    x = product(cov, rhs) |> List.flatten()
    inputs = Enum.map(rows, &{Linear, &1})

    {:ok, fit} =
      checked_fit(s, [{Gravity, []}], inputs,
        editing: false,
        prior: %{mean: mean, covariance: c}
      )

    assert fit.termination == :converged

    physical =
      Tuple.to_list(fit.state.position_km) ++
        Tuple.to_list(fit.state.velocity_km_s) ++ [fit.parameters.bias]

    for {v, e} <- Enum.zip(physical, Enum.zip_with(x, base, &Kernel.+/2)),
        do: assert_in_delta(v, e, 1.0e-12)

    for {row, i} <- Enum.with_index(cov), {v, j} <- Enum.with_index(row) do
      scale = :math.sqrt(Enum.at(row, i) * Enum.at(Enum.at(cov, j), j))
      assert abs(Enum.at(Enum.at(fit.covariance, i), j) - v) / scale < 1.0e-12
    end
  end

  defp checked_fit(s, forces, rows, opts) do
    expected = Orbital.Estimation.FrozenFit.estimate(s, forces, rows, opts)
    actual = Estimation.estimate(s, forces, rows, opts)

    assert :erlang.term_to_binary(actual, [:deterministic]) ==
             :erlang.term_to_binary(expected, [:deterministic])

    actual
  end

  test "sub-sigma prediction jitter can exhaust the update limit and retain the estimate" do
    rows = Enum.map(eye(7), fn row -> {Linear, {[row], [[1.0]], [0.04], :jitter}} end)

    assert {:ok, r} =
             checked_fit(fixture(), [{Gravity, []}], rows,
               editing: false,
               max_iterations: 3
             )

    assert r.termination == :max_iterations
    [first, second, third, _] = r.history
    assert first.cost < second.cost and second.cost < third.cost
    assert Enum.all?(r.history, &(&1.normalized_correction < 1))
  end

  test "wrong-sign derivatives trigger divergence on unchanged accepted observations" do
    s = fixture()
    # Seven orthogonal measurement rows, all needing a positive correction.
    rows = Enum.map(eye(7), fn row -> {Linear, {[row], [[1.0]], [1.0], -1}} end)

    assert {:error, {:diverged, h}} =
             checked_fit(s, [{Gravity, []}], rows, editing: false)

    assert length(h) == 3
    assert Enum.map(h, & &1.cost) == [7.0, 28.0, 112.0]
  end
end
