defmodule Orbital.Estimation.FilterUpdateTest do
  use ExUnit.Case, async: true
  alias Orbital.Estimation.Filter.{Algebra, FrozenAlgebra}
  alias Orbital.Estimation.{Filter, GNSS}
  alias Orbital.Foundation.{Epoch, Frame, Matrix, Spacecraft, StateVector}
  alias Orbital.Astro.Scenario

  defmodule Mask do
    def prepare(kind, %{state: s}) do
      {:ok,
       %Orbital.Estimation.Measurement{
         epochs: [s.epoch],
         epoch: s.epoch,
         frame: s.frame,
         type: :mask,
         observed: [10],
         units: [:km],
         covariance: [[1.0e-310]],
         data: kind
       }}
    end

    def evaluate(%{data: :invalid}, _, _), do: {:invalid, :below_mask}
    def evaluate(%{data: :overflow}, _, _), do: {:ok, %{predicted: [0], state_partials: []}}
  end

  defp scenario do
    st =
      StateVector.new!({6800, 0, 0}, {0, 7, 0}, Epoch.new!(0, :tai), Frame.earth_inertial_j2000())

    Scenario.new!(:arc, Spacecraft.new!(:sat, 100), st, duration_s: 60, output_step_s: 10)
  end

  test "both methods preserve callback ordering, gaps, edits and final-only statistics" do
    s = scenario()
    st = s.initial_state
    fix = GNSS.position(st.epoch, Frame.gcrf(), {6801, 0, 0}, GNSS.noise(0.01))
    observations = [%{fix | enabled: false}, {Mask, :invalid}, fix, %{fix | value: [7900, 0, 0]}]

    for method <- [:extended, :unscented] do
      opts = [
        method: method,
        covariance: Matrix.identity(6),
        output_epochs: [Epoch.add(st.epoch, 30)]
      ]

      {:ok, r} =
        Filter.run(s, [{Orbital.Astro.Propagators.Numerical.Gravity, []}], observations, opts)

      assert [%{kind: :measurement}, %{kind: :output}] = r.nodes

      assert [
               {0, :disabled, nil},
               {1, :invalid, :below_mask},
               {2, :accepted, nil},
               {3, :edited, nil}
             ] ==
               Enum.map(r.residuals, &{&1.index, &1.status, &1.reason})

      assert r.counts == %{disabled: 1, invalid: 1, accepted: 1, edited: 1}

      {:ok, final} =
        Filter.run(
          s,
          [{Orbital.Astro.Propagators.Numerical.Gravity, []}],
          observations,
          [history: false] ++ opts
        )

      assert final.residuals == []
      assert final.statistics == r.statistics
      assert final.nodes == [List.last(r.nodes)]

      assert {:error, :numerical_overflow} =
               Filter.run(
                 s,
                 [{Orbital.Astro.Propagators.Numerical.Gravity, []}],
                 [{Mask, :overflow}],
                 opts
               )
    end
  end

  test "frozen row-major binary64 cases agree with the original algebra" do
    for line <- File.stream!(Path.join(__DIR__, "fixtures/filter_update.txt")) do
      [name, mode, n, m, p, q, gate, x, f, h, r, noise, status, x1, f1, s, l, nis, white] =
        String.split(line)

      [n, m, p, q] = Enum.map([n, m, p, q], &String.to_integer/1)
      design = mode == "design"
      fun = if design, do: :update, else: :update_projected
      noise = if design, do: unpack(numbers(noise), m), else: rows(noise, q)

      args = [
        numbers(x),
        rows(f, p),
        rows(h, if(design, do: n, else: p)),
        numbers(r),
        noise,
        if(gate != "-", do: hd(numbers(gate)))
      ]

      for module <- [FrozenAlgebra, Algebra] do
        {:ok, state, factor, decision, covariance, packed, distance} = apply(module, fun, args)
        assert Atom.to_string(decision) == status

        actual = [
          state,
          factor,
          covariance,
          packed,
          [distance],
          Matrix.forward(packed, numbers(r))
        ]

        assert Enum.map(actual, &words/1) == [x1, f1, s, l, nis, white], name
      end
    end
  end

  test "ordered replay keeps the first arithmetic error and rejects ragged rows" do
    alias Orbital.Estimation.Native
    input = {:design, [1], [[3]], [[1]], [5], [[4]], 1, [[-2]]}
    edited = put_elem(input, 4, [6])
    singular = put_elem(put_elem(input, 3, [[0]]), 5, [[0]])
    malformed = put_elem(input, 2, [[1, 2], []])

    assert [
             {{:accepted, _, _}, 1.0, _, {[-10.0], {[[100.0]], [[10.0]], [-1.0]}}},
             {:edited, _, _, {[-12.0], {[[100.0]], [[10.0]], [-1.2]}}}
           ] = Native.filter_replay([input, edited])

    assert {:error, 1, :arithmetic} = Native.filter_replay([input, singular, malformed])
    assert {:error, 0, :dimensions} = Native.filter_replay([malformed, singular])
    assert {:ok, [1], [[3]], :edited, _, _, _} = Algebra.update([1], [[3]], [[1]], [6], [[4]], 1)
    assert_raise ArgumentError, fn -> Algebra.update([1], [[3]], [[1]], [6], [[4, 0]], 1) end

    assert_raise ArgumentError, fn ->
      Algebra.update([Integer.pow(2, 70)], [[3]], [[1]], [6], [[4]], 1)
    end
  end

  test "arithmetic failure matches the frozen calculation including discarded axes" do
    for module <- [FrozenAlgebra, Algebra] do
      for {x, l, h, r, b, gate} <- [
            {1, 1, 0, 1, 0, nil},
            {1, 3, 1.0e308, 0, 1, nil},
            {1, 1.0e200, 0, 5, 1, 1},
            {1, 1, 0, 1.0e308, 0.25, 1},
            {1, 1, 0, 1.0e200, 1, nil}
          ] do
        assert_raise ArithmeticError, fn -> module.update([x], [[l]], [[h]], [r], [[b]], gate) end
      end

      assert_raise ArithmeticError, fn ->
        module.update([1], [[3]], [[0], [0]], [1, 2], [[1], [1.0e154, 1.0e154]], 1)
      end

      assert_raise ArithmeticError, fn ->
        module.update_projected([1.0e308], [[1.3e154]], [[1]], [1.0e154], [[0]], nil)
      end
    end

    assert_raise ArithmeticError, fn ->
      Algebra.complete(:design, [1], [[3]], [[1]], [6], [[4]], 1, [[1.0e200]])
    end
  end

  test "overflow in a column skipped by a zero pivot fails even on edit" do
    for module <- [FrozenAlgebra, Algebra], n <- [2, 3], {r, gate} <- [{0, nil}, {38, 1}] do
      factor = List.duplicate([0, 0], n - 1) ++ [[1.6e308, -1.6e308]]

      assert_raise ArithmeticError, fn ->
        module.update_projected(Matrix.zeros(n), factor, [[6, 18]], [r], [[1]], gate)
      end
    end
  end

  test "raw reporting matches the original correlated and rectangular transformations bitwise" do
    x = [1, 2, 3]
    factor = [[2, 0, 0], [0.2, 1, 0], [-0.25, 0.3, 0.9]]
    h = Matrix.identity(3)
    residual = [2, -1, 0.5]
    noise = [[0.5], [0.1, 0.6], [-0.3, 0.2, 0.7]]
    rotation = [[0.6, -0.8, 0], [0.8, 0.6, 0], [0, 0, 1]]

    for {threshold, status} <- [{nil, :accepted}, {0.01, :edited}] do
      {:ok, _, _, ^status, _, compact, _} =
        FrozenAlgebra.update(x, factor, h, residual, noise, threshold)

      for transform <- [rotation, Enum.take(rotation, 2)] do
        expected = FrozenAlgebra.raw(transform, residual, compact)

        {_, _, ^status, _, _, actual} =
          Algebra.complete(:design, x, factor, h, residual, noise, threshold, transform)

        assert :erlang.term_to_binary(actual) == :erlang.term_to_binary(expected)
      end

      singular = rotation ++ [[0, 0, 0]]
      assert_raise ArithmeticError, fn -> FrozenAlgebra.raw(singular, residual, compact) end

      assert_raise ArithmeticError, fn ->
        Algebra.complete(:design, x, factor, h, residual, noise, threshold, singular)
      end
    end
  end

  defp rows(text, width), do: Enum.chunk_every(numbers(text), width)

  defp numbers(text) do
    for <<x::float <- Base.decode16!(text)>>, do: x
  end

  defp words(values),
    do: Base.encode16(for x <- List.flatten(values), into: <<>>, do: <<x::float>>)

  defp unpack(values, m), do: elem(Enum.map_reduce(1..m, values, &Enum.split(&2, &1)), 0)
end
