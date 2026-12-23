defmodule Orbital.MissionReference.PathBatchTest do
  use ExUnit.Case, async: false
  alias Orbital.Astro.{Propagators.J2, SphericalScene}
  alias Orbital.Astro.Environment.{CachedEnvironment, SourceBoundProvider}
  alias Orbital.Foundation.{CentralBody, Epoch, Frame, Pointing, StateVector}
  alias Orbital.Attitude.Motion
  alias Orbital.MissionAnalysis.Budget
  alias Orbital.MissionAnalysis.Path.{Checks.Angular, Policy, Runner, Result}
  alias Orbital.MissionReference.ReferenceResolution.Hold
  alias Orbital.MissionAnalysis.Path.Clearance
  alias Orbital.MissionReference.ReferenceResolution.RefinedScreen
  alias Orbital.MissionAnalysis.Native
  alias Orbital.Reflector.Path.Checks.ReflectedBeam
  @start 820_500_000.0
  @name "sampled_path_verification_long_hold"

  defmodule Custom do
    def prepare(_, _, _), do: {:ok, nil, %{}}
    def evaluate(_, _, _, _), do: {:ok, Result.new!([%{id: "custom", status: :supported}], %{})}
  end

  defmodule ScalarEnvironment do
    defdelegate at(epoch, data), to: CachedEnvironment
  end

  defmodule Conservative do
    @behaviour Orbital.MissionAnalysis.Path.Batch
    defdelegate prepare(refinement, asset, mode, cache, a, b), to: Hold
    def check(_, :reference, _, _, count, _), do: {:issue, min(2, count - 1)}
  end

  setup do
    {:ok, data} = SourceBoundProvider.load(SourceBoundProvider.checked_in_options())

    scene =
      SphericalScene.new!(
        CentralBody.earth(),
        Frame.earth_inertial_j2000(),
        :utc,
        {CachedEnvironment, data}
      )

    first =
      StateVector.new!({7000.0, 0.0, 0.0}, {0.0, 7.4, 0.0}, Epoch.new!(@start, :utc), scene.frame)

    states =
      Stream.iterate(first, fn s ->
        {:ok, next} = J2.coast(s, scene.body, 30, 30)
        next
      end)
      |> Enum.take(11)

    asset = %{id: "sat", trajectory: %{states: states}, capabilities: %{}}
    {sample, _, lookup} = RefinedScreen.build!([asset], 30, scene, true)
    %{asset: asset, scene: scene, sample: sample, lookup: lookup}
  end

  test "limb evaluation preserves full provider results and coverage errors", %{scene: scene} do
    point = Pointing.new!(scene.frame, {1, 0, 0, 0})
    full = %{scene | environment_provider: ScalarEnvironment}

    for t <- [820_497_599.999, 820_497_600.0, @start, 820_756_800.0, 820_756_800.001] do
      state =
        StateVector.new!({7000.0, 0.0, 0.0}, {0.0, 7.4, 0.0}, Epoch.new!(t, :utc), scene.frame)

      rule = %{kind: "body_limb", scene: scene, axis: {0, 1, 0}, low: -180, high: 180}
      result = Angular.evaluate(state, point, %{}, rule)
      assert result === Angular.evaluate(state, point, %{}, %{rule | scene: full})
      assert match?({:ok, _}, result) == (t >= 820_497_600.0 and t <= 820_756_800.0)
    end
  end

  defp phase(kind) do
    %{
      "kind" => kind,
      "mode_name" => "wait",
      "quaternion_wxyz" => [1, 0, 0, 0],
      "starts_after_s" => 0.0,
      "ends_after_s" => 299.875,
      "angular_velocity_inertial_deg_s" => if(kind == "hold", do: [0, 0, 0], else: [0, 0, -0.4]),
      "angular_acceleration_inertial_deg_s2" => [0, 0, 0]
    }
  end

  defp run(c, engine, opts \\ []) do
    config = fn kind ->
      %{
        "body_axis" => [0, 1, 0],
        "reference" => %{"kind" => kind},
        "minimum_angle_deg" => -180,
        "maximum_angle_deg" => 180
      }
    end

    limb =
      config.("body_limb")
      |> Map.put("minimum_angle_deg", Keyword.get(opts, :low, -180))
      |> Map.put("maximum_angle_deg", Keyword.get(opts, :high, 180))

    rules = [
      %{id: "sun", module: Angular, configuration: config.("sun")},
      %{id: "limb", module: Angular, configuration: limb},
      %{
        id: "beam",
        module: ReflectedBeam,
        configuration: %{
          "mirror_normal_body" => [0, 0, 1],
          "back_face_behavior" => "unknown",
          "solar_angular_radius_deg" => 0.25,
          "beam_padding_deg" => 0,
          "exclusion_regions" => []
        }
      }
    ]

    rules =
      if opts[:moon] do
        rules ++
          [
            %{
              id: "moon",
              module: Angular,
              configuration:
                config.("moon_limb")
                |> Map.put("minimum_angle_deg", opts[:moon])
                |> Map.put("body_axis", [0, 0, 1])
            }
          ]
      else
        rules
      end

    rules = if opts[:no_sun], do: tl(rules), else: rules

    rules =
      if opts[:custom],
        do: rules ++ [%{id: "extra", module: Custom, configuration: %{}}],
        else: rules

    modes = %{
      "wait" => %{"optical_behavior" => Keyword.get(opts, :behavior, "blocked_by_assumption")}
    }

    policy =
      Policy.new!(
        %{"sat" => %{rules: rules, modes: modes, activity_modes: %{}, transition_mode: "wait"}},
        compact_replay: true,
        sample_steps_s: Keyword.get(opts, :steps, [5, 1, 0.25]),
        max_samples_per_segment: 2000,
        max_cached_results: Keyword.get(opts, :limit, 128),
        max_evaluations: Keyword.get(opts, :budget, 20000)
      )

    runtime = Runner.prepare(policy, %{"sat" => c.asset}, %{}, c.scene)

    refinement = %{
      state_at: c.sample,
      path_state: c.lookup,
      screening: RefinedScreen,
      path_batch: if(engine, do: {Keyword.get(opts, :backend, Hold), engine}),
      moving_limb: opts[:certify] == true
    }

    # The planner wraps the refinement sampler to validate each returned state.
    checked = fn asset, t -> c.sample.(asset, t) end
    cache = %{path: runtime, path_source: {checked, refinement}}

    p = opts[:phase] || phase(Keyword.get(opts, :kind, "hold"))

    plan = %{
      "source_epoch_s" => @start,
      "destination_epoch_s" => @start + p["ends_after_s"],
      "phases" => [p],
      "hold_placement" => "before_slew"
    }

    Budget.with_stage_times(fn ->
      cache =
        if opts[:repeat] do
          {:ok, _, outgoing} =
            Runner.transition(c.asset, plan, "outgoing_transition", checked, cache)

          outgoing
        else
          cache
        end

      r = Runner.transition(c.asset, plan, "incoming_transition", checked, cache)
      index = tuple_size(r) - 1
      put_elem(r, index, elem(r, index).path.evaluations)
    end)
  end

  test "compact batch reference keeps scalar witnesses and rejects untrusted callbacks", c do
    {{:ok, ev, _}, stats} = run(c, :reference)
    assert stats[@name <> "_reference"] == 59 + 299 + 1199
    assert {:ok, ^ev, _} = elem(run(c, nil), 0)
    {{:infeasible, _, bad, _}, _} = run(c, :reference, high: 27)
    assert {:infeasible, _, ^bad, _} = elem(run(c, nil, high: 27), 0)

    for opts <- [[custom: true], [behavior: "reflecting"]] do
      {actual, stats} = run(c, :reference, opts)
      assert actual === elem(run(c, nil, opts), 0)
      refute stats[@name <> "_reference"]
    end

    assert {{:error, :path_evaluation_budget_exhausted, 12}, _} = run(c, :reference, budget: 12)
    sampler = c.sample
    other = %{c | sample: fn a, t -> sampler.(a, t) end}
    refute elem(run(other, :reference), 1)[@name <> "_reference"]
  end

  test "scalar review clears a conservative flag and continues to the true first issue", c do
    for opts <- [[], [high: 27]] do
      {result, stats} = run(c, :reference, [backend: Conservative] ++ opts)
      assert stats[@name <> "_reference"]
      scalar = elem(run(c, nil, opts), 0)

      assert Tuple.delete_at(result, tuple_size(result) - 1) ===
               Tuple.delete_at(scalar, tuple_size(scalar) - 1)
    end
  end

  test "nested grids reuse only supported interior decisions resident in this section", c do
    opts = [limit: 5000]
    {expected, _} = run(c, nil, opts)
    {actual, stats} = run(c, :reference, opts)
    assert actual === expected
    assert stats[@name <> "_skipped"] == 2 * (59 + 299)
    assert stats[@name <> "_reference"] == 1199

    {failed, stats} = run(c, :reference, high: 27, limit: 5000)
    assert {:infeasible, _, witness, _} = failed
    assert {:infeasible, _, ^witness, _} = elem(run(c, nil, high: 27, limit: 5000), 0)
    assert stats[@name <> "_flags"] > 0
    assert stats[@name <> "_skipped"] > 0
    assert stats[@name <> "_skipped"] < 2 * (59 + 299)
  end

  test "an incoming transition reuses the previous outgoing hold without changing evidence", c do
    {expected, _} = run(c, nil, repeat: true, limit: 5000)
    {actual, stats} = run(c, :reference, repeat: true, limit: 5000)
    assert actual === expected
    assert stats[@name <> "_repeated"] == 2 * (59 + 299 + 1199)
    assert stats[@name <> "_reference"] == 1199
  end

  test "global admission stops at the same callback with scalar and batched holds", c do
    opts = [steps: [1], no_sun: true, limit: 5000]
    {{:ok, evidence, cost}, _} = run(c, nil, opts)

    for {engine, extra} <- [{nil, []}, {:reference, []}, {:reference, [backend: Conservative]}] do
      admitted = fn limit ->
        Budget.with_admission(%{replay_evaluations: limit}, fn ->
          {result, stages} = run(c, engine, extra ++ opts)
          {:ok, result, stages}
        end)
      end

      assert {:ok, {:ok, ^evidence, ^cost}, times} = admitted.(cost)
      assert times["replay_evaluations"] == cost
      if engine, do: assert(times["path_reference_decisions"] > 0)

      for limit <- [11, 12, 131, 132, cost - 1] do
        error =
          assert_raise Orbital.MissionAnalysis.Admission.Rejection, fn -> admitted.(limit) end

        assert error.budget == :replay_evaluations
        assert error.stage == :replay
        assert error.required == limit + 1
      end
    end
  end

  test "a clear flag pays once, then the following scalar ticks pay normally", c do
    opts = [steps: [1], no_sun: true, limit: 5000]
    {expected, _} = run(c, nil, opts)
    {actual, stats} = run(c, :reference, [backend: Conservative] ++ opts)
    assert actual === expected
    assert stats[@name <> "_reference"] == 3
    assert stats[@name <> "_released"] == 122
  end

  @tag :integration
  test "native, scalar, ambiguous and failing chunks have the same accounting and evidence", c do
    unless Native.available?() do
      {_, 0} =
        System.cmd(Path.expand("../orbital_mission_analysis/native/platform/build"), [],
          stderr_to_stdout: true
        )

      Native.load!(
        "../orbital_mission_analysis/native/platform/target/release/liborbital_platform"
      )
    end

    lunar = Orbital.MissionReference.LunarFixture.attach(c)
    {expected, _} = run(lunar, :reference, moon: 10)
    {actual, stats} = run(lunar, :native, moon: 10)
    assert actual === expected
    assert stats[@name <> "_native"] > 0

    for limit <- [11, 12, 131, 132] do
      policy = %{
        max_evaluations: 1000,
        resources: nil,
        path_constraints: %{max_evaluations: 1000}
      }

      for engine <- [nil, :reference, :native] do
        {:bounded_schedule, error, timings} =
          Task.async(fn ->
            Budget.with_fleet_counters(
              %{replay_evaluations: limit},
              policy,
              [node()],
              fn counter ->
                Budget.with_worker_counters(counter, fn ->
                  error =
                    assert_raise Orbital.MissionAnalysis.Admission.Rejection, fn ->
                      run(c, engine, steps: [1], no_sun: true)
                    end

                  {:bounded_schedule, error, %{}}
                end)
              end
            )
          end)
          |> Task.await()

        assert error.budget == :replay_evaluations
        assert error.required == limit + 1
        assert timings["replay_callbacks"]["path"] == limit
      end
    end

    {:ok, s} = c.sample.(c.asset, @start + 1.0)
    rule = %{kind: "body_limb", scene: c.scene, axis: {0, 1, 0}, low: -180, high: 180}
    {:ok, r} = Angular.evaluate(s, Pointing.new!(s.frame, {1, 0, 0, 0}), %{}, rule)
    edge = r.metrics["angle_deg"]

    for opts <- [
          [],
          [no_sun: true],
          [high: 27],
          [high: edge],
          [budget: 12],
          [custom: true],
          [behavior: "unknown"]
        ] do
      {expected, _} = run(c, :reference, opts)
      {actual, stats} = run(c, :native, opts)
      assert actual === expected
      if opts in [[], [no_sun: true]], do: assert(stats[@name <> "_native"] > 0)
      if opts == [high: edge], do: assert(stats[@name <> "_ambiguous"] > 0)
    end
  end

  test "moving certificates preserve first issues and only cover supported interiors", c do
    phase = phase("slew")
    cells = c.lookup.(c.sample, c.scene, {:moving_cells, "sat"})
    rule = %{kind: "body_limb", scene: c.scene, axis: {0, 1, 0}, low: -180, high: 35}
    {spans, _} = Clearance.sweep(cells, phase, @start, rule, 0.25)
    assert spans != []

    for {a, b} <- spans, i <- 0..100 do
      t = a + (b - a) * i / 100
      {:ok, state} = c.sample.(c.asset, t)
      p = Pointing.new!(state.frame, Motion.kinematics_at_phase(phase, @start, t).quaternion)
      {:ok, r} = Angular.evaluate(state, p, %{}, rule)
      assert Result.status(r) == "supported"
    end

    for high <- [35, 180] do
      {expected, _} = run(c, nil, kind: "slew", high: high)
      {actual, stats} = run(c, nil, kind: "slew", high: high, certify: true)

      assert Tuple.delete_at(actual, tuple_size(actual) - 1) ===
               Tuple.delete_at(expected, tuple_size(expected) - 1)

      assert stats["sampled_path_verification_moving_certified_skips"] > 0
    end
  end

  test "Moon admission is explicit and a certified Moon keeps the hold batch eligible", c do
    assert_raise ArgumentError, ~r/moon_limb/, fn -> run(c, nil, moon: 10) end
    c = Orbital.MissionReference.LunarFixture.attach(c)
    {{:ok, ev, _}, stats} = run(c, :reference, moon: 10)
    assert stats[@name <> "_reference"] > 0
    assert {:ok, ^ev, _} = elem(run(c, nil, moon: 10), 0)
    {{:infeasible, _, bad, _}, stats} = run(c, :reference, moon: 120)
    refute stats[@name <> "_reference"]
    assert {:infeasible, _, ^bad, _} = elem(run(c, nil, moon: 120), 0)
  end

  test "a proven interior Earth or Moon dip rejects a grid with two supported endpoints", c do
    alias Orbital.Foundation.Quaternion, as: Q
    c = Orbital.MissionReference.LunarFixture.attach(c)
    {:ok, u, _} = Orbital.Astro.Environment.Moon.disc(c.scene.moon, @start + 2.5, {7000, 18.5, 0})
    {:ok, q} = Orbital.Attitude.Alignment.from_direction(u, {0, 0, 1})
    start_q = Q.multiply(Q.increment({0, 0, -90}), q)

    for {id, orientation, limits} <- [
          {"limb", [1, 0, 0, 0], [low: 0]},
          {"moon", Tuple.to_list(start_q), [moon: 10]}
        ] do
      p = %{
        phase("slew")
        | "ends_after_s" => 5.0,
          "angular_velocity_inertial_deg_s" => [0, 0, 36],
          "quaternion_wxyz" => orientation
      }

      opts = [steps: [5], phase: p] ++ limits
      assert {{:ok, _, _}, _} = run(c, nil, opts)

      assert {{:infeasible, :path_constraint_violated, ev, _}, _} =
               run(c, nil, [certify: true] ++ opts)

      untagged = Keyword.put(opts, :phase, Map.delete(p, "mode_name"))

      assert {{:infeasible, :path_constraint_violated, _, _}, _} =
               run(c, nil, [certify: true] ++ untagged)

      row = Enum.find(ev["angular_phase_checks"], &(&1["rule_id"] == id))
      assert row["status"] == "violated"
      assert row["bounds"]["minimum_upper_bound_deg"] < row["bounds"]["minimum_angle_deg"]
      assert row["bounds"]["starts_at_s"] == @start
      assert row["bounds"]["ends_at_s"] == @start + 5

      assert {{:infeasible, :path_constraint_violated, _, _}, _} =
               run(c, nil, Keyword.put(opts, :steps, [0.01]))
    end
  end
end
