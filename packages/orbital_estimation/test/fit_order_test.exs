defmodule Orbital.Estimation.FitOrderTest do
  use ExUnit.Case, async: false
  alias Orbital.Astro.{Propagators.Numerical.Gravity, Scenario}
  alias Orbital.Estimation
  alias Orbital.Estimation.{FrozenFit, GNSS, Measurement, Problem}
  alias Orbital.Foundation.{Epoch, Frame, Matrix, Spacecraft, StateVector}

  defmodule Sensor do
    @behaviour Measurement
    def prepare({i, opts}, %{state: st}) do
      {:ok,
       %Measurement{
         epoch: st.epoch,
         epochs: [st.epoch],
         frame: st.frame,
         units: [:km],
         type: :test,
         observed: [Keyword.get(opts, :value, 0)],
         covariance: [[Keyword.get(opts, :variance, 1)]],
         parameters: Keyword.get(opts, :parameters, %{}),
         data: opts,
         id: i,
         raw_transform: Keyword.get(opts, :raw),
         enabled: Keyword.get(opts, :enabled, true)
       }}
    end

    def evaluate(m, _, _) do
      send(self(), {:called, m.id})

      case m.data[:action] do
        :raise ->
          raise "sensor"

        :invalid ->
          {:invalid, :unavailable}

        :error ->
          {:error, :missing}

        _ ->
          h = [Keyword.get(m.data, :partial, 1), 0, 0, 0, 0, -0.0]

          e = %{
            predicted: [0],
            state_partials: [{m.epoch, [h]}],
            parameter_partials: Keyword.get(m.data, :direct, %{})
          }

          if m.data[:late] && Process.get({:called, m.id}) do
            {:ok,
             %{
               e
               | predicted: [100],
                 state_partials: m.data[:late_blocks],
                 parameter_partials: m.data[:late_direct] || %{}
             }}
          else
            Process.put({:called, m.id}, true)
            {:ok, e}
          end
      end
    end
  end

  defp scenario do
    st =
      StateVector.new!(
        {6800, 0, 0},
        {0, 7.65, 0},
        Epoch.new!(0, :tai),
        Frame.earth_inertial_j2000()
      )

    Scenario.new!(:fit, Spacecraft.new!(:sat, 100), st, duration_s: 0, output_step_s: 1)
  end

  defp prior do
    %{mean: Problem.state_vector(scenario().initial_state), covariance: Matrix.identity(6)}
  end

  defp row(i, opts \\ []), do: {Sensor, {i, opts}}

  defp calls do
    receive do
      {:called, i} ->
        Process.delete({:called, i})
        [i | calls()]
    after
      0 -> []
    end
  end

  defp compare(rows, opts \\ []) do
    run = fn mod ->
      result = mod.estimate(scenario(), [{Gravity, []}], rows, opts)
      {result, calls()}
    end

    expected = run.(FrozenFit)
    actual = run.(Estimation)

    assert :erlang.term_to_binary(actual, [:deterministic]) ==
             :erlang.term_to_binary(expected, [:deterministic])

    actual
  end

  test "empty, collinear and unconstrained parameter designs fail before any update" do
    assert {{:error, :rank_deficient}, []} = compare([])
    assert {{:error, :rank_deficient}, [1, 2]} = compare([row(1), row(2)])
    st = scenario().initial_state
    fix = GNSS.pv(st.epoch, st.frame, st.position_km, st.velocity_km_s, Matrix.identity(6))
    assert {{:error, :rank_deficient}, [1]} = compare([fix, row(1, parameters: %{free: 1})])
  end

  test "prior alone constrains the physical state and the empty accepted set stabilizes" do
    assert {{:ok, r}, []} =
             compare([],
               prior: prior(),
               tolerance: 1,
               max_iterations: 2 ** 70,
               divergence_limit: 2 ** 64 + 1
             )

    assert r.termination == :converged
    assert r.evaluations == 2
    assert r.covariance == prior().covariance
    assert Enum.map(r.history, & &1.wrms) == [nil, nil]

    assert {{:ok, m}, []} =
             compare([row(1, enabled: false)], prior: prior(), warmup: 2 ** 70, max_iterations: 1)

    assert m.termination == :max_iterations
    assert m.evaluations == 2
  end

  test "prior or built-in failure prevents the next callback" do
    bad = %{
      prior()
      | mean: [0, 0, 0, 0, 0, 0],
        covariance: Matrix.diagonal([1.0e-310, 1, 1, 1, 1, 1])
    }

    assert {{:error, :numerical_overflow}, []} = compare([row(1)], prior: bad)
    st = scenario().initial_state
    bad_fix = GNSS.position(st.epoch, st.frame, {0, 0, 0}, Matrix.diagonal([1.0e-310, 1, 1]))
    assert {{:error, :numerical_overflow}, []} = compare([bad_fix, row(1)])
  end

  test "fold fails on scalar row 64, never earlier, and a callback failure precedes tail solve" do
    huge = row(1, variance: 1.0e-310)
    assert {{:error, :numerical_overflow}, seen} = compare([huge | Enum.map(2..65, &row/1)])
    assert seen == Enum.to_list(1..64)

    assert {{:error, {:measurement, 62, :invalid_partials}}, seen} =
             compare([huge | Enum.map(2..62, &row/1)] ++ [row(63, partial: nil), row(64)])

    assert seen == Enum.to_list(1..63)

    assert {{:error, {:measurement, 1, :missing}}, [1, 2]} =
             compare([huge, row(2, action: :error)])
  end

  test "record arithmetic precedes partial validation and partial validation precedes callbacks" do
    for bad <- [:bad, nil, [], [0], 1.0e16, 2 ** 70] do
      for opts <- [[partial: bad], [parameters: %{a: 1}, direct: %{a: [bad]}]] do
        assert {{:error, {:measurement, 0, :invalid_partials}}, [1]} =
                 compare([row(1, opts), row(2)])
      end
    end

    assert {{:error, :numerical_overflow}, [1]} =
             compare([row(1, value: 2, raw: [[1.0e308]], partial: nil), row(2)])

    assert {{:error, :numerical_overflow}, [1]} =
             compare([row(1, value: 1, variance: 1.0e-310, partial: nil), row(2)])

    assert_raise RuntimeError, "sensor", fn ->
      Estimation.estimate(scenario(), [{Gravity, []}], [row(1, action: :raise)])
    end

    assert calls() == [1]
  end

  test "edited partials are ignored and disabled and invalid rows retain their order" do
    rows = [row(1, late: true), row(2, enabled: false), row(3, action: :invalid), row(4)]
    assert {{:ok, r}, seen} = compare(rows, prior: prior())
    assert seen == List.duplicate([1, 3, 4], 3) |> List.flatten()
    assert Enum.map(r.residuals, & &1.status) == [:edited, :disabled, :invalid, :accepted]
    assert hd(r.residuals).raw === [-100]
    assert Enum.map(r.history, & &1.accepted) == [2, 1, 1]
  end

  test "invalid block and direct values on edited rows never reach the decoder" do
    st = scenario().initial_state
    prior = %{mean: prior().mean ++ [1], covariance: Matrix.identity(7)}

    for bad <- [:bad, nil, [], [0], 1.0e16, 2 ** 70], field <- [:late_blocks, :late_direct] do
      blocks = [{st.epoch, [[if(field == :late_blocks, do: bad, else: 1), 0, 0, 0, 0, 0]]}]
      direct = %{a: [if(field == :late_direct, do: bad, else: 1)]}

      rows = [
        row(1, late: true, parameters: %{a: 1}, late_blocks: blocks, late_direct: direct),
        row(2)
      ]

      assert {{:ok, r}, [1, 2, 1, 2, 1, 2]} = compare(rows, prior: prior)
      assert hd(r.residuals).status == :edited
    end
  end

  test "a missing built-in sample surfaces only after settling the preceding observations" do
    alias Orbital.Estimation.Fit
    st = scenario().initial_state
    fix = GNSS.position(st.epoch, st.frame, {0, 0, 0}, Matrix.identity(3))

    prepare = fn rows ->
      {:ok, p} = Problem.prepare(scenario(), [{Gravity, []}], rows, [])
      Fit.prepare(p)
    end

    p = prepare.([fix])
    assert_raise KeyError, fn -> Fit.run(p, %{}, %{}, [], p.x, 0, nil) end
    p = prepare.([row(1, partial: nil), fix])
    assert {:error, {:measurement, 0, :invalid_partials}} = Fit.run(p, %{}, %{}, [], p.x, 0, nil)
    assert calls() == [1]
  end

  test "a frame provider runs during preparation only" do
    epoch = Epoch.new!(830_000_000, :utc)
    st = %{scenario().initial_state | epoch: epoch}
    s = %{scenario() | initial_state: st}
    fix = GNSS.pv(epoch, Frame.itrf(), {6800, 0, 0}, {0, 7, 0}, Matrix.identity(6))

    policy = fn t ->
      send(self(), {:policy, t})
      Orbital.Astro.EarthOrientation.Timeline.nominal()
    end

    {:ok, r} =
      Estimation.estimate(s, [{Gravity, []}], [fix], frame_policy: policy, editing: false)

    assert r.evaluations >= 2
    assert_received {:policy, ^epoch}
    refute_received {:policy, _}
  end

  test "built-in arcs cross once per evaluation and custom models stop at each barrier" do
    alias Orbital.Estimation.Native
    Code.ensure_loaded!(Native)
    session = :trace.session_create(:fit_calls, self(), [])
    on_exit(fn -> :trace.session_destroy(session) end)
    mfa = {Native, :fit_chunk, 3}
    st = scenario().initial_state
    fix = GNSS.pv(st.epoch, st.frame, st.position_km, st.velocity_km_s, Matrix.identity(6))

    for {rows, count} <- [{List.duplicate(fix, 24), 1}, {Enum.map(1..27, &row/1), 28}] do
      assert 1 = :trace.function(session, mfa, true, [:call_count])
      {:ok, r} = Estimation.estimate(scenario(), [{Gravity, []}], rows, prior: prior())
      assert {:call_count, n} = :trace.info(session, mfa, :call_count)
      :trace.function(session, mfa, false, [:call_count])
      assert n == r.evaluations * count
    end
  end
end
