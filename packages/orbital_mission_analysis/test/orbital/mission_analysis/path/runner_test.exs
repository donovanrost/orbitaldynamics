defmodule Orbital.MissionAnalysis.Path.RunnerTest do
  use ExUnit.Case, async: true
  alias Orbital.Foundation.{Epoch, Frame, StateVector, Trajectory}
  alias Orbital.MissionAnalysis
  alias Orbital.MissionAnalysis.{Asset, Request, Evaluation, WindowRefinement}
  alias Orbital.Attitude.Motion
  alias Orbital.Foundation.Pointing
  alias Orbital.Foundation.Quaternion
  alias Orbital.MissionAnalysis.Attitude.Policy, as: AttitudePolicy
  alias Orbital.MissionAnalysis.Path.{Policy, Result, Runner}

  defmodule Model do
    def id, do: "test.path_runner.model"
    def capabilities, do: %{"id" => "path-test"}
    def prepare(r, _, _), do: {:ok, r.parameters, %{}}

    def evaluate(_, _, _),
      do: {:ok, Evaluation.new!([%{"id" => "physical", "passed" => true}], %{})}

    def pointing_law(_, _), do: Orbital.Attitude.Law.supplied(__MODULE__)

    def at(state, p),
      do: {:ok, Pointing.new!(state.frame, Quaternion.increment({0, 0, p["angle"]}))}

    def activity_mode(mode, _) do
      status =
        case mode["parameters"]["service"] do
          "enabled" -> "supported"
          "disabled" -> "violated"
          _ -> "unknown"
        end

      {:ok, Result.new!([%{"id" => "service", "status" => status}], %{})}
    end
  end

  defmodule Check do
    @behaviour Orbital.MissionAnalysis.Path.Check
    def id, do: "test.runner.1"

    def prepare(_, _, config) do
      revision = Process.get(:path_prepare_count, 0) + 1
      Process.put(:path_prepare_count, revision)
      {:ok, {config, revision}, %{"revision" => revision}}
    end

    def evaluate(state, p, mode, {config, revision}) do
      t = Epoch.to_seconds(state.epoch)
      angle = Quaternion.distance_deg({1, 0, 0, 0}, p.quaternion)

      status =
        case config["kind"] do
          "dip" ->
            if t > 12.1 and t < 12.9, do: "violated", else: "supported"

          "orientation" ->
            if angle < 10, do: "violated", else: "supported"

          "outgoing" ->
            if t > 30 and t < 39 and angle > 40 and angle < 50, do: "violated", else: "supported"

          "unknown" ->
            "unknown"

          "error" ->
            :error

          _ ->
            "supported"
        end

      if status == :error,
        do: {:error, :source_down},
        else:
          {:ok,
           Result.new!([%{"id" => "guard", "status" => status}], %{
             "revision" => revision,
             "angle_deg" => angle,
             "mode" => mode
           })}
    end
  end

  defp frame, do: Frame.new!(:toy, :toy, :inertial)
  defp state(t), do: StateVector.new!({2000, 0, 0}, {0, 0, 0}, Epoch.new!(t, :tai), frame())

  defp asset,
    do:
      Asset.new!(
        "a",
        %Trajectory{scenario_id: "toy", states: Enum.map(0..100//5, &state/1), assumptions: %{}},
        %{Model => %{}},
        %{}
      )

  defp request(id \\ "r", opts \\ []) do
    Request.new!(id, Model, :opaque,
      activity_type: "activity",
      starts_at_s: Keyword.get(opts, :start, 20),
      ends_at_s: Keyword.get(opts, :stop, 30),
      duration_s: Keyword.get(opts, :duration, 2),
      time_scale: :tai,
      value: Keyword.get(opts, :value, 1),
      parameters: %{"angle" => Keyword.get(opts, :angle, 0)},
      resource_costs: %{}
    )
  end

  defp policy(kind, steps \\ [5, 0.25], opts \\ []) do
    modes =
      Keyword.get(opts, :modes, %{
        "on" => %{"service" => "enabled"},
        "off" => %{"service" => "disabled"},
        "unknown" => %{}
      })

    names = Keyword.get(opts, :requests, ["r"])
    activity_mode = Keyword.get(opts, :activity_mode, "on")

    a = %{
      activity_modes: Map.new(names, &{&1, activity_mode}),
      transition_mode: Keyword.get(opts, :transition_mode, "on"),
      modes: modes,
      rules: [%{id: "guard", module: Check, configuration: %{"kind" => kind}}]
    }

    Policy.new!(%{"a" => a},
      sample_steps_s: steps,
      max_evaluations: Keyword.get(opts, :budget, 10000),
      max_samples_per_segment: Keyword.get(opts, :samples, 1000)
    )
  end

  defp initial,
    do: %{
      epoch: Epoch.new!(0, :tai),
      frame: frame(),
      quaternion: {1, 0, 0, 0},
      angular_velocity_deg_s: {0, 0, 0}
    }

  defp plan(angle \\ 0) do
    pose = fn t ->
      %{
        "epoch_s" => t,
        "quaternion_wxyz" => Tuple.to_list(Quaternion.increment({0, 0, angle})),
        "angular_velocity_inertial_deg_s" => [0, 0, 0]
      }
    end

    {:ok, p} =
      Motion.transition(pose.(10), pose.(20), %{
        max_rate_deg_s: 10,
        max_accel_deg_s2: 10,
        settling_s: 0
      })

    p
  end

  defp runtime(p, requests \\ [request()]),
    do: %{path: Runner.prepare(p, %{"a" => asset()}, requests, nil)}

  defp run(p, requests \\ [request()]) do
    attitude = attitude(p)

    refinement =
      WindowRefinement.new!(
        state_at: fn _, t -> {:ok, state(t)} end,
        tracking_lookback_s: 1,
        time_tolerance_s: 0.01,
        max_extra_evaluations: 128
      )

    MissionAnalysis.run([asset()], requests, nil,
      max_sample_gap_s: 5,
      asset_separation_s: 0,
      window_refinement: refinement,
      attitude: attitude
    )
  end

  defp attitude(p, horizon \\ nil) do
    AttitudePolicy.new!(
      %{
        "a" => %{
          max_rate_deg_s: 10,
          max_accel_deg_s2: 10,
          settling_s: 0,
          initial: initial(),
          pointing_configurations: %{Model => %{}}
        }
      },
      profile_step_s: 1,
      derivative_step_s: 0.1,
      search_step_s: 1,
      max_candidate_starts: 100,
      max_evaluations: 10000,
      horizon: horizon,
      path_constraints: p
    )
  end

  defmodule Supplement do
    defdelegate prepare(asset, context, config), to: Check
    defdelegate evaluate(state, point, mode, session), to: Check
    def phase_check(_, _, _, _), do: {:continuous, "supported"}
    def phase_admission(_), do: fn _, _ -> :ok end
  end

  defp angular(reference) do
    %{
      id: "angular",
      module: Orbital.MissionAnalysis.Path.Checks.Angular,
      configuration: %{
        "body_axis" => [1, 0, 0],
        "reference" => reference,
        "minimum_angle_deg" => 0,
        "maximum_angle_deg" => 180
      }
    }
  end

  defp evaluate_transition(p, plan, scene \\ nil, state_at \\ nil) do
    cache = %{path: Runner.prepare(p, %{"a" => asset()}, [request()], scene)}

    Runner.transition(
      asset(),
      plan,
      "transition",
      state_at || fn _, t -> {:ok, state(t)} end,
      cache
    )
  end

  defp assert_proof_references(evidence) do
    proofs = evidence["angular_phase_checks"]
    sections = Map.get(evidence, "saved_motion_sections", [evidence])

    for section <- sections,
        level <- section["levels"],
        sample <- [level["first_issue"] | Map.get(level, "samples", [])],
        is_map(sample),
        %{"phase_proof_index" => index} = marker <- sample["rules"] do
      assert index >= 0

      assert %{"rule_id" => id, "status" => "supported", "bounds" => %{}} =
               Enum.fetch!(proofs, index)

      assert marker["rule_id"] == id
    end

    assert Runner.brief(evidence)["angular_phase_checks"] == proofs
  end

  test "proofs follow right-sided ownership at discontinuous saved-mode joins" do
    rule = angular(%{"kind" => "inertial", "direction" => [1, 0, 0]})
    p = put_in(policy("pass", [1, 0.5]).assets["a"].rules, [rule])
    base = plan()
    hold = Enum.find(base["phases"], &(&1["kind"] == "hold"))
    left = Map.merge(hold, %{"mode_name" => "on", "ends_after_s" => 5})

    right =
      Map.merge(hold, %{
        "mode_name" => "off",
        "starts_after_s" => 5,
        "quaternion_wxyz" => [0, 0, 0, 1]
      })

    motion = %{base | "phases" => [left, right]}
    assert {:ok, evidence, cache} = evaluate_transition(p, motion)
    assert cache.path.evaluations == 2
    assert_proof_references(evidence)

    for section <- evidence["saved_motion_sections"],
        level <- section["levels"],
        sample <- level["samples"] do
      [marker] = sample["rules"]
      proof = Enum.fetch!(evidence["angular_phase_checks"], marker["phase_proof_index"])

      if sample["epoch_s"] < 15 do
        assert proof["bounds"]["upper_angle_deg"] < 0.001
      else
        assert proof["bounds"]["lower_angle_deg"] > 179.999
      end
    end

    [dip] = policy("dip").assets["a"].rules
    mixed = put_in(p.assets["a"].rules, [rule, dip])
    assert {:infeasible, _, failed_section, _} = evaluate_transition(mixed, motion)
    assert failed_section["levels"] && failed_section["angular_phase_checks"]
    assert_proof_references(failed_section)

    assert {:error, :path_evaluation_budget_exhausted, _} =
             evaluate_transition(%{p | max_evaluations: 1}, motion)
  end

  test "a rejected prefix retains proof references and full first-issue details for mixed rules" do
    p = policy("dip", [0.25])
    [other] = p.assets["a"].rules
    rule = angular(%{"kind" => "inertial", "direction" => [0, 1, 0]})
    assert {:infeasible, _, baseline, _} = evaluate_transition(p, plan())
    Process.delete(:path_prepare_count)

    assert {:infeasible, _, evidence, _} =
             evaluate_transition(put_in(p.assets["a"].rules, [rule, other]), plan())

    assert_proof_references(evidence)
    [level] = evidence["levels"]
    [orig] = baseline["levels"]

    for {row, old} <- Enum.zip(level["samples"], orig["samples"]) do
      [angular, measured] = row["rules"]
      assert measured == hd(old["rules"])

      if row["status"] == "supported",
        do:
          assert(
            Enum.at(evidence["angular_phase_checks"], angular["phase_proof_index"])["rule_id"] ==
              "angular"
          )
    end

    assert hd(level["first_issue"]["rules"])["checks"]
    assert level["first_issue"]["epoch_s"] == orig["first_issue"]["epoch_s"]
  end

  test "legacy continuous verdicts remain supplementary" do
    p = policy("pass", [1])
    [rule] = p.assets["a"].rules
    p = put_in(p.assets["a"].rules, [%{rule | module: Supplement}])
    assert {:ok, e, _} = evaluate_transition(p, plan())
    assert Enum.all?(hd(e["levels"])["samples"], &hd(&1["rules"])["checks"])
  end

  defmodule MutableSun do
    alias Orbital.Astro.Environment.FixedEnvironment
    defdelegate at(epoch, config), to: FixedEnvironment
    defdelegate describe(config), to: FixedEnvironment
    defdelegate sun_direction_rate_bound(config, interval), to: FixedEnvironment
  end

  test "inconclusive and violated phases keep point measurements" do
    base = angular(%{"kind" => "inertial", "direction" => [0, 1, 0]})

    for {minimum, verdict} <- [{90, "inconclusive"}, {91, "continuous_fixed_axis_phase"}] do
      rule = put_in(base.configuration["minimum_angle_deg"], minimum)
      p = put_in(policy("pass", [1]).assets["a"].rules, [rule])
      result = evaluate_transition(p, plan())
      evidence = if minimum == 90, do: elem(result, 1), else: elem(result, 2)
      assert hd(evidence["angular_phase_checks"])["coverage"] == verdict
      for sample <- hd(evidence["levels"])["samples"], do: assert(hd(sample["rules"])["checks"])
    end
  end

  defp sun_scene do
    alias Orbital.Astro.Environment.FixedEnvironment
    alias Orbital.Astro.SphericalScene
    alias Orbital.Foundation.CentralBody
    body = CentralBody.new!(:toy, 1, equatorial_radius_km: 1, j2: 0)

    environment =
      FixedEnvironment.new!(frame(), Epoch.new!(0, :tai),
        sun_direction: {1, 0, 0},
        rotation_rate_rad_s: 0,
        rotation_angle_rad: 0,
        starts_at_s: 0,
        ends_at_s: 100
      )

    scene = SphericalScene.new!(body, frame(), :tai, {FixedEnvironment, environment})
    {scene, body, environment}
  end

  test "Sun proof reuse preserves sample domain failures and requires deterministic provider coverage" do
    {scene, body, environment} = sun_scene()
    alias Orbital.Astro.SphericalScene
    sun = angular(%{"kind" => "sun"})
    sp = put_in(policy("pass", [1]).assets["a"].rules, [sun])

    assert {:error, {:path_rule_error, "angular", :spacecraft_inside_reference_body}, _} =
             evaluate_transition(sp, plan(), scene, fn _, t ->
               {:ok, if(t == 11, do: %{state(t) | position_km: {0, 0, 0}}, else: state(t))}
             end)

    mutable = SphericalScene.new!(body, frame(), :tai, {MutableSun, environment})
    assert {:ok, evidence, _} = evaluate_transition(sp, plan(), mutable)

    baseline =
      for level <- evidence["levels"],
          row <- level["samples"],
          do: {row["epoch_s"], row["status"]}

    assert Enum.all?(hd(evidence["levels"])["samples"], &hd(&1["rules"])["checks"])

    assert Enum.any?(
             evidence["angular_phase_checks"],
             &(&1["coverage"] == "continuous_fixed_axis_phase")
           )

    assert {:error, {:path_rule_error, "angular", :spacecraft_inside_reference_body}, _} =
             evaluate_transition(sp, plan(), scene, fn _, t ->
               {:ok, %{state(t) | position_km: {0, 0, 0}}}
             end)

    assert {:ok, evidence, cache} = evaluate_transition(sp, plan(), scene)

    assert Enum.any?(
             hd(evidence["levels"])["samples"],
             &Map.has_key?(hd(&1["rules"]), "phase_proof_index")
           )

    assert cache.path.evaluations == 2

    assert baseline ==
             for(
               level <- evidence["levels"],
               row <- level["samples"],
               do: {row["epoch_s"], row["status"]}
             )

    for level <- evidence["levels"],
        row <- level["samples"],
        %{"phase_proof_index" => _} = marker <- row["rules"] do
      assert map_size(marker) == 3
    end
  end

  test "a coarse limb witness rejects on the same initial, parked and chained acquisition" do
    {scene, _, _} = sun_scene()
    p = %{policy("pass", [2, 0.25]) | compact_replay: true}
    custom = %{path: Runner.prepare(p, %{"a" => asset()}, [request()], scene)}
    rule = angular(%{"kind" => "body_limb"}) |> put_in([:configuration, "minimum_angle_deg"], 20)
    p = put_in(p.assets["a"].rules, [rule])
    cache = %{path: Runner.prepare(p, %{"a" => asset()}, [request()], scene)}
    sample = fn _, t -> {:ok, state(t)} end

    pose = fn t, angle ->
      %{
        "epoch_s" => t,
        "quaternion_wxyz" => Tuple.to_list(Quaternion.increment({0, 0, angle})),
        "angular_velocity_inertial_deg_s" => [0, 0, 0]
      }
    end

    wait = %{
      "hold_mode" => "off",
      "switch_mode" => "on",
      "initial_mode" => "off",
      "entry_s" => 1,
      "exit_s" => 1,
      "minimum_dwell_s" => 1,
      "park_minimum_dwell_s" => 30,
      "park_quaternion_wxyz" => [1, 0, 0, 0]
    }

    limits = %{
      initial: initial(),
      max_rate_deg_s: 10,
      max_accel_deg_s2: 10,
      settling_s: 1,
      wait_policy: wait
    }

    for {t, angle, placement} <- [
          {0, 0, "in_place_standby"},
          {10, 45, "parked"},
          {60, 45, "in_place_standby"}
        ] do
      {:ok, plan} = Motion.acquire(pose.(t, angle), pose.(85, 175), limits, "r")
      assert plan["hold_placement"] == placement
      assert {nil, ^custom} = Runner.probe(asset(), plan, sample, custom)

      assert {%{"rule_id" => "angular", "epoch_s" => epoch}, checked} =
               Runner.probe(asset(), plan, sample, cache)

      assert checked.path.evaluations > 0

      assert {:infeasible, :path_constraint_violated, evidence, _} =
               Runner.transition(asset(), plan, "incoming_transition", sample, cache)

      assert hd(evidence["levels"])["first_issue"]["epoch_s"] == epoch
      limited = put_in(cache.path.policy.max_samples_per_segment, 1)
      assert {nil, ^limited} = Runner.probe(asset(), plan, sample, limited)
    end
  end

  test "sampled limb rules use only the sample budget" do
    {scene, _, _} = sun_scene()
    p = policy("pass", [100], budget: 2)

    rule = %{
      id: "limb",
      module: Orbital.MissionAnalysis.Path.Checks.Angular,
      configuration: %{
        "body_axis" => [1, 0, 0],
        "reference" => %{"kind" => "body_limb"},
        "minimum_angle_deg" => -180,
        "maximum_angle_deg" => 180
      }
    }

    p = put_in(p.assets["a"].rules, [rule])
    cache = %{path: Runner.prepare(p, %{"a" => asset()}, [request()], scene)}

    assert {:ok, evidence, cache} =
             Runner.transition(
               asset(),
               plan(),
               "transition",
               fn _, t -> {:ok, state(t)} end,
               cache
             )

    assert cache.path.evaluations == 2
    refute Map.has_key?(evidence, "angular_phase_checks")
  end

  test "interior angular exclusion vetoes a sampled-supported slew in either screening mode" do
    alias Orbital.MissionAnalysis.Path.Checks.Angular
    p = policy("pass", [100])
    direction = Quaternion.rotate(Quaternion.increment({0, 0, 23}), {1, 0, 0})

    rule = %{
      module: Angular,
      id: "guard",
      configuration: %{
        "body_axis" => [1, 0, 0],
        "minimum_angle_deg" => 1,
        "maximum_angle_deg" => 180,
        "reference" => %{"kind" => "inertial", "direction" => Tuple.to_list(direction)}
      }
    }

    p = put_in(p.assets["a"].rules, [rule])

    s = %{
      "epoch_s" => 0,
      "quaternion_wxyz" => [1, 0, 0, 0],
      "angular_velocity_inertial_deg_s" => [0, 0, 0]
    }

    d = %{
      s
      | "epoch_s" => 16,
        "quaternion_wxyz" => Tuple.to_list(Quaternion.increment({0, 0, 90}))
    }

    {:ok, path} =
      Motion.transition(s, d, %{max_rate_deg_s: 10, max_accel_deg_s2: 10, settling_s: 0})

    clipped =
      Motion.SavedMotion.clip(%{
        "starts_at_s" => 8,
        "ends_at_s" => 11,
        "source_plan" => path,
        "mode" => "on"
      })

    for path <- [path, clipped],
        cache <- [runtime(p), Map.put(runtime(p), :limb_intervals, %{})] do
      assert {:infeasible, :path_constraint_violated, row, _} =
               Runner.transition(asset(), path, "test", fn _, t -> {:ok, state(t)} end, cache)

      assert Enum.any?(
               row["angular_phase_checks"],
               &(&1["status"] == "violated" and &1["coverage"] == "continuous_fixed_axis_phase")
             )
    end

    assert {:ok, result} = run(p, [request("r", angle: 90)])
    assert result["activities"] == []
  end

  test "coarse support and fine violation are both retained and any observed violation vetoes the path" do
    p = policy("dip")

    assert {:infeasible, :path_constraint_violated, evidence, _} =
             Runner.transition(
               asset(),
               plan(),
               "test",
               fn _, t -> {:ok, state(t)} end,
               runtime(p)
             )

    assert evidence["resolution_status"] == "changes_across_tested_steps"
    [coarse, fine] = evidence["levels"]
    assert coarse["status"] == "supported"
    assert fine["status"] == "violated"
    assert fine["first_issue"]["epoch_s"] == 12.25
    assert fine["coverage"] == "prefix_stopped_at_first_unsupported_sample"
    assert {:ok, coarse_plan} = run(policy("dip", [5]))
    assert length(coarse_plan["activities"]) == 1
    assert {:ok, fine_plan} = run(p)
    assert fine_plan["activities"] == []
  end

  test "cache identity includes orientation and captured check sessions are reused" do
    cache = runtime(policy("orientation", [5]))

    assert {:infeasible, _, _, cache} =
             Runner.transition(asset(), plan(0), "test", fn _, t -> {:ok, state(t)} end, cache)

    assert {:ok, evidence, cache} =
             Runner.transition(asset(), plan(90), "test", fn _, t -> {:ok, state(t)} end, cache)

    assert evidence["status"] == "supported"
    assert Process.get(:path_prepare_count) == 1
    assert Runner.describe(cache.path)["rule_evaluation_count"] == 4
    assert hd(Runner.describe(cache.path)["captured_rules"])["assumptions"]["revision"] == 1
  end

  test "unknown modes, sample limits and unavailable path coverage cannot become supported" do
    cache = runtime(policy("pass", [1], transition_mode: "not-declared"))

    assert {:unknown, :payload_mode_not_declared, _, _} =
             Runner.transition(asset(), plan(), "test", fn _, t -> {:ok, state(t)} end, cache)

    cache = runtime(policy("pass", [1], samples: 2))

    assert {:unknown, :path_constraint_unknown, e, _} =
             Runner.transition(asset(), plan(), "test", fn _, t -> {:ok, state(t)} end, cache)

    assert hd(e["levels"])["reason"] == "path_sample_budget_exhausted"
    beyond = %{plan() | "source_epoch_s" => -1}

    assert {:unknown, :path_outside_coverage, _, _} =
             Runner.transition(
               asset(),
               beyond,
               "test",
               fn _, t -> {:ok, state(t)} end,
               runtime(policy("pass"))
             )
  end

  test "provider failures and shared path-evaluation budget exhaustion abort instead of looking feasible" do
    assert {:error, {:path_rule_error, "guard", :source_down}, _} =
             Runner.transition(
               asset(),
               plan(),
               "test",
               fn _, t -> {:ok, state(t)} end,
               runtime(policy("error"))
             )

    assert {:error, :path_evaluation_budget_exhausted, _} =
             Runner.transition(
               asset(),
               plan(),
               "test",
               fn _, t -> {:ok, state(t)} end,
               runtime(policy("pass", [1], budget: 1))
             )
  end

  test "service-incompatible activity modes never fulfill a physically eligible request" do
    assert {:ok, report} = run(policy("pass", [1], activity_mode: "off"))
    assert report["activities"] == []
    attempt = hd(hd(report["selection_decisions"])["attitude_assessment"]["attempts"])
    assert attempt["path_checks"]["activity"]["status"] == "violated"
    assert {:ok, report} = run(policy("pass", [1], activity_mode: "unknown"))
    assert hd(report["selection_decisions"])["reason"] == "attitude_feasibility_unknown"
  end

  test "inserting a new activity cannot create an unchecked violating successor slew" do
    future = request("future", start: 40, stop: 50, duration: 5, value: 100)
    earlier = request("earlier", start: 20, stop: 25, duration: 5, angle: 90)
    p = policy("outgoing", [1], requests: ["future", "earlier"])
    assert {:ok, report} = run(p, [future, earlier])
    assert Enum.map(report["activities"], & &1["request_id"]) == ["future"]
    rejected = Enum.find(report["selection_decisions"], &(&1["request_id"] == "earlier"))
    attempt = hd(rejected["attitude_assessment"]["attempts"])
    assert attempt["path_checks"]["outgoing"]["status"] == "violated"

    assert hd(report["attitude_planning"]["transitions"])["path_evidence"]["status"] ==
             "supported"
  end

  test "policy validation shares request-to-mode bindings and still validates each distinct map" do
    p = policy("pass")
    a = p.assets["a"]
    p = Policy.validate!(%{p | assets: %{"a" => a, "b" => a}})
    assert :erts_debug.same(p.assets["a"].activity_modes, p.assets["b"].activity_modes)
    bad = %{a | activity_modes: %{"r" => :invalid}}
    assert_raise ArgumentError, fn -> Policy.validate!(%{p | assets: %{"a" => a, "b" => bad}}) end
  end

  test "bounded caches recharge evicted work and preserve the exact callback ceiling" do
    p = %{policy("pass", [1]) | max_cached_results: 2, max_evaluations: 2_000_000}
    assert Policy.validate!(p) == p
    assert_raise ArgumentError, fn -> Policy.validate!(%{p | max_cached_results: nil}) end
    assert_raise ArgumentError, fn -> Policy.validate!(%{p | max_cached_results: 0}) end
    assert Policy.describe(p)["max_cached_results"] == 2

    sampler = fn _, t -> {:ok, state(t)} end
    cache = runtime(p)
    {:ok, evidence, cache} = Runner.transition(asset(), plan(), "test", sampler, cache)
    count = cache.path.evaluations
    assert count > 2
    assert map_size(cache.path.values["a"]) <= 2
    {:ok, ^evidence, again} = Runner.transition(asset(), plan(), "test", sampler, cache)
    assert again.path.evaluations > count
    exhausted = put_in(again.path.policy.max_evaluations, again.path.evaluations)

    assert {:error, :path_evaluation_budget_exhausted, _} =
             Runner.transition(asset(), plan(90), "test", sampler, exhausted)
  end

  test "releasing an asset preserves other cache hits, provenance and exact exhausted-budget behavior" do
    a = asset()
    b = %{a | id: "b"}
    p = policy("pass", [5])
    p = %{p | assets: Map.put(p.assets, b.id, p.assets[a.id])}
    sampler = fn _, t -> {:ok, state(t)} end
    at = fn _, c -> {:ok, {1, 0, 0, 0}, c} end
    cache = %{path: Runner.prepare(p, %{"a" => a, "b" => b}, [request()], nil)}
    assert {:ok, _, cache} = Runner.activity(a, request(), %{}, 20, 22, at, sampler, cache)
    assert {:ok, evidence, cache} = Runner.transition(b, plan(), "test", sampler, cache)
    assert Enum.any?(Map.keys(cache.path.values["a"]), &(elem(&1, 0) == :service_mode))
    b_values = cache.path.values["b"]
    count = cache.path.evaluations
    cache = put_in(cache.path.policy.max_evaluations, count)
    before = Runner.describe(cache.path)
    released = Runner.release_asset(cache, "a")
    refute Map.has_key?(released.path.values, "a")
    assert released.path.values["b"] === b_values
    assert Runner.describe(released.path) === before
    assert {:ok, ^evidence, same} = Runner.transition(b, plan(), "test", sampler, released)
    assert same.path.evaluations == count

    assert {:error, :path_evaluation_budget_exhausted, _} =
             Runner.transition(b, plan(90), "test", sampler, same)

    assert_raise ArgumentError, ~r/path cache for asset a has been released/, fn ->
      Runner.activity(a, request(), %{}, 20, 22, at, sampler, released)
    end

    assert_raise ArgumentError, ~r/path cache for asset a has been released/, fn ->
      Runner.transition(a, plan(), "test", sampler, released)
    end

    finished = Runner.release(released)
    assert finished.path.values == %{}
    assert Runner.describe(finished.path) === before
    assert Runner.release(finished) === finished
    assert Runner.release_asset(%{path: nil}, "a") == %{path: nil}
    assert Runner.release(%{path: nil}) == %{path: nil}
  end

  test "final horizon retires supported, violated and unknown assets while keeping evidence and errors" do
    alias Orbital.MissionAnalysis.Attitude.Horizon
    a = asset()
    b = %{a | id: "b"}
    assets = %{"a" => a, "b" => b}
    sampler = fn _, t -> {:ok, state(t)} end
    terminal = %{frame: frame(), quaternion: {1, 0, 0, 0}, mode: "on"}

    h = %{
      start: Epoch.new!(0, :tai),
      stop: Epoch.new!(100, :tai),
      terminals: %{"a" => terminal, "b" => terminal}
    }

    for {kind, status} <- [{"pass", "supported"}, {"dip", "violated"}] do
      p = policy(kind, [0.25])
      p = %{p | assets: Map.put(p.assets, "b", p.assets["a"])}
      ap = attitude(p, h)
      ap = %{ap | assets: Map.put(ap.assets, "b", %{ap.assets["a"] | initial: :unknown})}
      cache = %{path: Runner.prepare(p, assets, [request()], nil)}
      assert {:ok, report, cache} = Horizon.finish(assets, [], ap, sampler, cache)
      assert report["assets"]["a"]["status"] == status
      assert report["assets"]["b"]["status"] == "unknown"

      assert Orbital.MissionAnalysis.ReportData.encode(report)["assets"]["a"][
               "terminal_path_evidence"
             ]["levels"] != []

      assert cache.path.values == %{}
      assert cache.path.released_assets == MapSet.new(["a", "b"])
      assert cache.path.evaluations > 0
    end

    p = policy("pass", [5], budget: 1)
    cache = runtime(p)

    assert {:error, :path_evaluation_budget_exhausted} =
             Horizon.finish(
               %{"a" => a},
               [],
               attitude(p, %{h | terminals: %{"a" => terminal}}),
               sampler,
               cache
             )
  end

  test "result admission rejects empty/invalid evidence and keeps unknown separate from supported" do
    assert_raise ArgumentError, fn -> Result.new!([], %{}) end
    assert_raise ArgumentError, fn -> Result.new!([%{"id" => "x", "status" => "safe"}], %{}) end

    r =
      Result.new!(
        [%{"id" => "x", "status" => "supported"}, %{"id" => "y", "status" => "unknown"}],
        %{}
      )

    assert Result.status(r) == "unknown"
  end
end
