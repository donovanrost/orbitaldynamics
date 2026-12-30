defmodule Orbital.MissionAnalysis.Resource.RunnerTest do
  use ExUnit.Case, async: true
  alias Orbital.Foundation.{Epoch, Frame, StateVector, Trajectory}
  alias Orbital.MissionAnalysis
  alias Orbital.MissionAnalysis.{Asset, Request, WindowRefinement}

  defmodule Model do
    @behaviour Orbital.MissionAnalysis.Model
    def id, do: "test.runner.1"
    def capabilities, do: %{"id" => "resource-test-model"}
    def prepare(r, _, _), do: {:ok, r.parameters, %{}}

    def evaluate(_, _, _),
      do:
        {:ok,
         Orbital.MissionAnalysis.Evaluation.new!(
           [%{"id" => "physical", "passed" => true}],
           %{}
         )}

    def activity_mode(_, _),
      do:
        {:ok,
         Orbital.MissionAnalysis.Path.Result.new!(
           [%{"id" => "mode", "status" => "supported"}],
           %{}
         )}

    def replay_safe_pointing?(session), do: session["unsafe"] != true

    def pointing_law(_, _), do: Orbital.Attitude.Law.supplied(__MODULE__)

    def at(state, c),
      do:
        {:ok,
         Orbital.Foundation.Pointing.new!(
           state.frame,
           Orbital.Foundation.Quaternion.increment({0, 0, c["angle"]})
         )}
  end

  defmodule Guard do
    @behaviour Orbital.MissionAnalysis.Path.Check
    def id, do: "test.runner.2"
    def prepare(_, _, _), do: {:ok, nil, %{}}

    def evaluate(_, _, _, _),
      do:
        {:ok,
         Orbital.MissionAnalysis.Path.Result.new!(
           [%{"id" => "guard", "status" => "supported"}],
           %{}
         )}
  end

  defmodule Fuel do
    @behaviour Orbital.MissionAnalysis.Resource.Model
    def id, do: "test.runner.3"

    def prepare(_, context, c) do
      token = make_ref()
      send(self(), {:prepared, token})

      {:ok,
       %{
         token: token,
         fail: c["fail"],
         contact: c["contact"],
         context: context,
         nonlinear: c["nonlinear"],
         reserve: Map.get(c, "reserve", 0),
         switch_units: c["switch_units"],
         unknown: c["unknown"]
       }, %{"units" => "kg"}}
    end

    def initial(_), do: %{"fuel_kg" => 100.0}
    def boundaries(_), do: []

    def search_boundaries(session, source) do
      send(self(), {:contact_source, source.provenance})

      case session.contact do
        "unknown" -> {:unknown, %{"reason" => "missing_geometry"}}
        "error" -> {:error, :contact_provider_down}
        _ -> {:ok, [], :null}
      end
    end

    def step(state, input, dt, session) do
      send(self(), {:stepped, session.token})

      if session.fail do
        {:error, :resource_provider_down}
      else
        burn = if session.nonlinear, do: state["fuel_kg"] * 0.01, else: 0.1
        next = %{"fuel_kg" => state["fuel_kg"] - dt * burn}
        margin = next["fuel_kg"] - session.reserve

        checks = [
          %{
            "id" => "fuel",
            "status" => if(margin >= 0, do: "supported", else: "violated"),
            "margin" => margin,
            "margin_unit" => if(session.switch_units && input.epoch_s > 0, do: "g", else: "kg")
          }
        ]

        checks =
          if session.unknown,
            do: checks ++ [%{"id" => "dynamics", "status" => "unknown"}],
            else: checks

        {:ok, next, Orbital.MissionAnalysis.Path.Result.new!(checks, %{})}
      end
    end
  end

  defmodule NativeState do
    defstruct fuel_kg: 100.0
  end

  defmodule NativeMetrics do
    defstruct [:axis]
  end

  defmodule NativeFuel do
    def id, do: "test.resource_runner.native_fuel"
    alias Orbital.MissionAnalysis.Path.{Result, CheckResult}
    def prepare(_, _, c), do: {:ok, c, %{}}
    def initial(_), do: %NativeState{}
    def boundaries(_), do: []

    def step(state, _, dt, c) do
      next = %{state | fuel_kg: state.fuel_kg - dt * 0.1}

      {:ok, next,
       %Result{
         checks: [
           %CheckResult{
             id: "fuel",
             status: if(c["unknown"], do: :unknown, else: :supported),
             details: %{reason: :native_fuel}
           }
         ],
         metrics: %NativeMetrics{axis: {1, 0, 0}}
       }}
    end
  end

  test "resource state stays a struct through steps and converts only in the completed report" do
    assert {:ok, report} = run([], module: NativeFuel, configuration: %{}, steps: [5, 1])

    for level <- levels(report) do
      assert_in_delta level["final_state"]["fuel_kg"], 95, 1.0e-9
      assert level["final_state"]["__struct__"] == nil
      assert hd(level["samples"])["metrics"]["axis"] == [1, 0, 0]
    end

    assert report == report |> :json.encode() |> IO.iodata_to_binary() |> :json.decode()
  end

  test "native failure details and metric structs survive scheduling explanations" do
    assert {:ok, report} =
             run([request("r")], module: NativeFuel, configuration: %{"unknown" => true})

    assert report["activities"] == []
    issues = hd(report["requests"])["scheduling_summary"]["constraint_issues"]
    assert Enum.any?(issues, &(&1["reason"] == "native_fuel" and &1["status"] == "unknown"))
    assert report == report |> :json.encode() |> IO.iodata_to_binary() |> :json.decode()
  end

  defp frame, do: Frame.new!(:toy, :toy, :inertial)
  defp state(t), do: StateVector.new!({2000, 0, 0}, {0, 0, 0}, Epoch.new!(t, :tai), frame())

  defp asset,
    do:
      Asset.new!(
        "a",
        %Trajectory{
          scenario_id: "resource",
          states: Enum.map(0..200//5, &state/1),
          assumptions: %{}
        },
        %{Model => %{}},
        %{"tokens" => 10, "energy_wh" => 100}
      )

  defp request(id, opts \\ []) do
    Request.new!(id, Model, :opaque,
      activity_type: "test",
      starts_at_s: Keyword.get(opts, :start, 20),
      ends_at_s: Keyword.get(opts, :stop, 30),
      duration_s: Keyword.get(opts, :duration, 10),
      time_scale: :tai,
      value: Keyword.get(opts, :value, 1),
      parameters: %{"angle" => Keyword.get(opts, :angle, 0)},
      resource_costs: Keyword.get(opts, :costs, %{"tokens" => 1})
    )
  end

  defp battery(opts \\ []) do
    phases =
      ~w(activity brake hold slew_accelerate slew_cruise slew_decelerate settle ramp_to_tracking)

    %{
      "initial_wh" => Keyword.get(opts, :initial, 35),
      "capacity_wh" => 100,
      "reserve_wh" => Keyword.get(opts, :reserve, 10),
      "charge_efficiency" => 1,
      "discharge_efficiency" => 1,
      "phase_load_w" =>
        Map.new(
          phases,
          &{&1,
           if(&1 in ~w(brake slew_accelerate slew_cruise slew_decelerate ramp_to_tracking),
             do: Keyword.get(opts, :motion, 0),
             else: 0
           )}
        ),
      "generation" => Keyword.get(opts, :generation, %{"kind" => "constant", "power_w" => 0})
    }
  end

  defp policy(requests, opts) do
    idle =
      Map.merge(
        %{"power_load_w" => Keyword.get(opts, :idle_load, 0)},
        Keyword.get(opts, :idle_inputs, %{})
      )

    path =
      Orbital.MissionAnalysis.Path.Policy.new!(
        %{
          "a" => %{
            activity_modes: Map.new(requests, &{&1.id, "active"}),
            transition_mode: "transit",
            modes: %{
              "active" => %{"power_load_w" => Keyword.get(opts, :active_load, 360)},
              "transit" => %{"power_load_w" => Keyword.get(opts, :idle_load, 0)},
              "standby" => idle
            },
            rules: [%{id: "guard", module: Guard, configuration: %{}}]
          }
        },
        sample_steps_s: [5, 1],
        max_evaluations: 100_000,
        max_samples_per_segment: 1000
      )

    resource =
      Orbital.MissionAnalysis.Resource.Policy.new!(
        %{
          "a" => [
            %{
              id: "store",
              module: Keyword.get(opts, :module, Orbital.MissionAnalysis.Resource.Battery),
              configuration: Keyword.get(opts, :configuration, battery(opts)),
              exclusive_cost_keys: ["energy_wh"]
            }
            | Keyword.get(opts, :extra_models, [])
          ]
        },
        sample_steps_s: Keyword.get(opts, :steps, [7, 1]),
        max_intervals_per_asset: Keyword.get(opts, :intervals, 2000),
        max_evaluations: Keyword.get(opts, :budget, 100_000)
      )

    initial = %{
      epoch: Epoch.new!(0, :tai),
      frame: frame(),
      quaternion: {1, 0, 0, 0},
      angular_velocity_deg_s: {0, 0, 0}
    }

    Orbital.MissionAnalysis.Attitude.Policy.new!(
      %{
        "a" => %{
          max_rate_deg_s: 10,
          max_accel_deg_s2: 5,
          settling_s: 0,
          initial: initial,
          pointing_configurations: %{Model => %{}}
        }
      },
      profile_step_s: 1,
      derivative_step_s: 0.1,
      search_step_s: 1,
      max_candidate_starts: 128,
      max_evaluations: 100_000,
      path_constraints: path,
      resources: resource,
      horizon: %{
        start: Epoch.new!(0, :tai),
        stop: Epoch.new!(Keyword.get(opts, :stop, 50), :tai),
        terminals: %{"a" => %{frame: frame(), quaternion: {1, 0, 0, 0}, mode: "standby"}}
      }
    )
  end

  defp run(requests, opts \\ []) do
    p = Keyword.get_lazy(opts, :policy, fn -> policy(requests, opts) end)

    refinement =
      WindowRefinement.new!(
        state_at: fn _, t -> {:ok, state(t)} end,
        tracking_lookback_s: 1,
        time_tolerance_s: 0.01,
        max_extra_evaluations: 128
      )

    MissionAnalysis.run(Keyword.get(opts, :assets, [asset()]), requests, nil,
      max_sample_gap_s: 5,
      asset_separation_s: 0,
      window_refinement: refinement,
      attitude: p
    )
  end

  defp energy(report), do: report["attitude_planning"]["resource_feasibility"]
  defp levels(report), do: energy(report)["assets"]["a"]["models"] |> hd() |> Map.fetch!("levels")

  test "compact recorder replay preserves charges and margins across steady and writing modes" do
    alias Orbital.MissionAnalysis.Resource.{DataStorage, Runner}

    config = %{
      "capacity_bit" => 100,
      "max_write_bit_s" => 4,
      "max_read_bit_s" => 4,
      "phase_data_rate_bit_s" => %{"hold" => 1}
    }

    {:ok, session, assumptions} = DataStorage.prepare(asset(), %{}, config)

    model = %{
      id: "store",
      module: DataStorage,
      session: session,
      assumptions: assumptions,
      initial: DataStorage.initial(session),
      boundary_status: :complete
    }

    segments =
      for {a, b, rate, phase} <- [
            {0, 20, 0, "activity"},
            {20, 30, 2, "activity"},
            {30, 40, 0, "activity"},
            {40, 50, 0, "hold"}
          ] do
        %{
          start: a,
          stop: b,
          scope: "test",
          phase: phase,
          mode: %{"parameters" => %{"data_rate_bit_s" => rate}},
          profile: Orbital.Attitude.Profile.hold(a, b, {1, 0, 0, 0})
        }
      end

    replay = fn compact ->
      base = policy([request("x")], steps: [1])
      p = put_in(base.resources.compact_replay, compact)
      cache = %{resource: %{evaluations: 0, policy: p.resources}}

      {:ok, %{"models" => [%{"levels" => [level]}]}, next} =
        Runner.sampled(
          asset(),
          segments,
          [22.5],
          [model],
          p,
          fn _, t -> {:ok, state(t)} end,
          cache,
          false
        )

      assert next.resource.evaluations == 52
      assert level["propagated_interval_count"] == 51
      Map.delete(level, "samples")
    end

    assert replay.(true) === replay.(false)
  end

  defp booked_fixture do
    alias Orbital.MissionAnalysis.Resource.Runner
    r = request("r")
    {:ok, %{"activities" => [activity]}} = run([r])
    ids = ~w(a b c d)
    duplicate = fn map -> Map.new(ids, &{&1, map["a"]}) end
    p = policy([r], intervals: 100)

    p = %{
      p
      | assets: duplicate.(p.assets),
        horizon: %{p.horizon | terminals: duplicate.(p.horizon.terminals)},
        resources: %{p.resources | compact_replay: true, assets: duplicate.(p.resources.assets)},
        path_constraints: %{p.path_constraints | assets: duplicate.(p.path_constraints.assets)}
    }

    assets = Map.new(ids, &{&1, %{asset() | id: &1}})
    sessions = Map.new(ids, &{{&1, r.id}, r.parameters})
    resource = Runner.prepare(p.resources, assets, %{r.id => r}, sessions, nil)
    activities = Enum.map(ids, &Map.put(activity, "asset_id", &1))

    values =
      Map.new(
        ids,
        &{{:orientation, &1, r.id, 20.5},
         {:ok, <<1.0::float, 0.0::float, 0.0::float, 0.0::float>>}}
      )

    {assets, activities, p, %{values: values, evaluations: 0, resource: resource}}
  end

  defp sweep({assets, activities, policy, cache}, workers, opts \\ []) do
    alias Orbital.MissionAnalysis.{Budget, Resource.Runner}

    sample = fn asset, t ->
      if opts[:failed_asset] == asset.id, do: {:error, :unavailable}, else: {:ok, state(t)}
    end

    project = fn id ->
      fn run ->
        if opts[:crash] == id, do: Process.exit(self(), :kill)
        if id == "a", do: Process.sleep(8)
        run.(sample, nil)
      end
    end

    cache =
      if workers == 1, do: cache, else: Map.put(cache, :resource_lookahead, {workers, project})

    ref = make_ref()

    capture = fn _, id, row ->
      Process.put(ref, [id | Process.get(ref, [])])
      row
    end

    cache = Map.put(cache, :verification_capture, capture)

    p = %{
      policy
      | max_evaluations: opts[:attitude] || policy.max_evaluations,
        resources: %{
          policy.resources
          | max_evaluations: opts[:resource] || policy.resources.max_evaluations
        }
    }

    cache = put_in(cache.resource.policy, p.resources)

    {outcome, stages} =
      Budget.with_stage_times(fn ->
        try do
          Budget.with_admission(%{replay_evaluations: opts[:admission] || 100_000}, fn ->
            Budget.run(opts[:work] != nil, %{"max_evaluations" => opts[:work]}, fn ->
              Budget.guard(fn ->
                case Runner.finish(assets, activities, p, sample, cache) do
                  {:ok, report, final} ->
                    {:ok, report,
                     %{attitude: final.evaluations, resource: final.resource.evaluations}}

                  error ->
                    error
                end
              end)
            end)
          end)
        rescue
          e in Orbital.MissionAnalysis.Admission.Rejection -> {:error, e}
        end
      end)

    {{outcome, Enum.reverse(Process.delete(ref) || [])}, stages}
  end

  test "only identical bound detour edges can reuse resource timeline commands" do
    alias Orbital.MissionAnalysis.{Budget, Resource.Runner}
    {assets, [activity | _], policy, cache} = booked_fixture()
    sample = fn _, t -> {:ok, state(t)} end
    rule = %{id: "sensor", axis: {1, 0, 0}, reference: {0, 0, 1}, low: 1, high: 180}
    set = Orbital.Attitude.Motion.KeepOut.new!([rule])
    p = update_in(policy.assets["a"], &Map.merge(&1, %{keep_out: set, detour_reuse: true}))

    replay = fn cfg, row, prior ->
      {{:ok, _, next}, stages} =
        Budget.with_stage_times(fn ->
          Runner.assess(assets["a"], [row], cfg, sample, prior)
        end)

      {next, Map.get(stages, "keep_out_reused_edges", 0)}
    end

    {first, 0} = replay.(p, activity, cache)
    assert {_, 1} = replay.(p, activity, first)

    moved =
      activity
      |> update_in(["attitude_profile", Access.at(0), "epoch_s"], &(&1 + 1.0e-10))
      |> update_in(["starts_at_s"], &(&1 + 1.0e-10))

    assert {_, 0} = replay.(p, moved, first)
    changed = update_in(p.assets["a"].max_rate_deg_s, &(&1 + 1.0e-10))
    assert {_, 0} = replay.(changed, activity, first)
    assert {_, 0} = replay.(policy, activity, first)
  end

  test "booked workers reuse the same orientation hits and settle reports and charges in order" do
    fixture = booked_fixture()
    {serial, _} = sweep(fixture, 1)
    assert {{:ok, _, counts}, ~w(a b c d)} = serial
    assert counts.attitude > 0
    {assets, activities, policy, cache} = fixture

    assert {{{:ok, _, cold}, _}, _} =
             sweep({assets, activities, policy, %{cache | values: %{}}}, 1)

    assert cold.attitude == counts.attitude + 4

    for workers <- [2, 4] do
      assert {^serial, stages} = sweep(fixture, workers)
      assert stages["booked_completed"] == 4
      assert {^serial, lost} = sweep(fixture, workers, crash: "b")
      assert lost["booked_worker_losses"] == 1
      assert lost["booked_lost_reservation_per_kind"] == 202
    end

    unsafe = put_in(cache.resource.sessions[{"a", "r"}]["unsafe"], true)

    assert {^serial, %{"booked_gate_ineligible" => 1}} =
             sweep({assets, activities, policy, unsafe}, 4)
  end

  test "a failed booked assessment stops in order without retaining later evidence" do
    fixture = booked_fixture()

    for workers <- [1, 2, 4] do
      assert {{{:error, :unavailable}, ~w(a b)}, stages} =
               sweep(fixture, workers, failed_asset: "c")

      if workers > 1 do
        assert stages["booked_completed"] == 3
        refute stages["booked_serial_fallbacks"]
      end
    end
  end

  test "zero-cost unknown rows neither reserve battery work nor disable other workers" do
    {assets, activities, policy, cache} = booked_fixture()
    incomplete = update_in(cache.resource.prepared, &Map.delete(&1, "c"))
    policy = put_in(policy.assets["b"].initial, :unknown)
    fixture = {assets, activities, policy, incomplete}
    {serial, _} = sweep(fixture, 1)
    assert {{:ok, %{"assets" => reports}, _}, ~w(a b c d)} = serial
    assert reports["c"]["reason"] == "resource_configuration_missing"
    assert reports["b"]["reason"] == "initial_attitude_unknown"

    # Only a and d need battery grants. All four still have endpoint checks.
    assert {^serial, stages} = sweep(fixture, 4, admission: 2 * 2 * 2 * 2 * 101 + 8)
    assert stages["booked_gate_enabled"] == 1
    assert stages["booked_completed"] == 2
    refute stages["booked_lost_reservation_per_kind"]
  end

  test "admission reserves endpoint checks after a complete set of retries" do
    fixture = booked_fixture()
    # Four batteries, two attempts, two kinds, two cadences, and two endpoints each.
    limit = 4 * 2 * 2 * 2 * 101 + 4 * 2
    assert {serial, _} = sweep(fixture, 1)
    assert {^serial, %{"booked_gate_enabled" => 1}} = sweep(fixture, 4, admission: limit)
    assert {^serial, %{"booked_gate_admission" => 1}} = sweep(fixture, 4, admission: limit - 1)
  end

  test "tight caps preserve the first failure and the exact evidence prefix" do
    fixture = booked_fixture()
    {{{:ok, _, counts}, _}, _} = sweep(fixture, 1)

    for {kind, limit, gate} <- [
          {:admission, counts["replay_evaluations"], "admission"},
          {:attitude, counts.attitude, "attitude"},
          {:resource, counts.resource, "resource"},
          {:work, counts["replay_evaluations"], "work_budget"}
        ],
        n <- [limit, limit - 1, div(limit, 2) + 1] do
      {serial, _} = sweep(fixture, 1, [{kind, n}])
      assert {^serial, stages} = sweep(fixture, 4, [{kind, n}])
      assert stages["booked_gate_#{gate}"] == 1

      if n == limit do
        assert {{:ok, _, _}, ~w(a b c d)} = serial
      else
        assert {{:error, _}, prefix} = serial
        assert prefix in [~w(a b), ~w(a b c)]
      end
    end
  end

  defmodule ScalarBattery do
    alias Orbital.MissionAnalysis.Resource.Battery
    defdelegate id(), to: Battery
    defdelegate initial(s), to: Battery
    defdelegate boundaries(s), to: Battery
    defdelegate step(state, input, dt, s), to: Battery
    defdelegate search_boundaries(s, source), to: Battery
    defdelegate replay_deterministic?(s), to: Battery

    def prepare(asset, ctx, c) do
      {:ok, s, assumptions} = Battery.prepare(asset, ctx, c)
      # Keep the declared model identity and force the same evaluator
      # through the custom callback path for an exact report comparison.
      {:ok, %{s | generation_module: Orbital.MissionAnalysis.BatteryReplayCase.Callback},
       assumptions}
    end
  end

  test "public planning dispatches declared batteries and preserves the scalar report" do
    alias Orbital.MissionAnalysis.Budget
    opts = [stop: 180, idle_load: 100, initial: 10, reserve: 4, steps: [1]]
    {{:ok, report}, stages} = Budget.with_stage_times(fn -> run([], opts) end)
    assert Map.fetch!(stages, "battery_declared_intervals") > 0

    {{:ok, scalar}, counts} =
      Budget.with_stage_times(fn -> run([], Keyword.put(opts, :module, ScalarBattery)) end)

    refute counts["battery_declared_intervals"]
    assert report === scalar
  end

  test "public planning batches a heater and its store without changing the report" do
    alias Orbital.MissionAnalysis.{Budget, ThermalFixture}
    alias Orbital.MissionAnalysis.Resource.ThermalNetwork

    config =
      ThermalFixture.config([ThermalFixture.node("a", 280), ThermalFixture.node("b", 280)], [])
      |> ThermalFixture.heater()
      |> Map.put("battery_resource_id", "store")
      |> put_in(["heaters", Access.at(0), "enabled_modes"], ["standby"])

    network = %{
      id: "network",
      module: ThermalNetwork,
      configuration: config,
      exclusive_cost_keys: []
    }

    inputs = %{"network_heat_w" => %{}, "network_operating" => [], "network_rejection_w_k" => %{}}
    opts = [stop: 180, steps: [1], extra_models: [network], idle_inputs: inputs]
    {{:ok, report}, counts} = Budget.with_stage_times(fn -> run([], opts) end)
    assert Map.fetch!(counts, "electrothermal_rows") > 0
    assert {:ok, scalar} = Budget.run(true, nil, fn -> run([], opts) end)
    assert report === scalar
    assert_in_delta hd(levels(report))["final_state"]["heater_energy_j"], 500.0, 10.0
  end

  test "constant idle draw integrates analytically across every cadence" do
    assert {:ok, report} =
             run([], stop: 180, idle_load: 100, initial: 10, reserve: 4, steps: [37, 11])

    assert energy(report)["status"] == "supported"
    assert report["attitude_planning"]["planning_status"] == "supported"

    for level <- levels(report) do
      assert_in_delta level["final_state"]["energy_wh"], 5, 1.0e-10
      assert_in_delta level["state_extrema"]["energy_wh"]["min"], 5, 1.0e-10
      assert level["uncovered_intervals"] == []
      assert level["evaluated_through_s"] == 180
      times = Enum.map(level["samples"], & &1["epoch_s"])
      assert Enum.all?(Enum.chunk_every(times, 2, 1, :discard), fn [a, b] -> b > a end)
      assert level["propagated_interval_count"] == level["requested_interval_count"]
      assert level["maximum_requested_interval_s"] <= level["sample_step_s"]
    end
  end

  test "declared charging boundaries and capacity clipping cannot borrow curtailed energy" do
    generation = %{
      "kind" => "piecewise_constant",
      "intervals" => [
        %{"starts_at_s" => 0, "ends_at_s" => 60, "power_w" => 360},
        %{"starts_at_s" => 60, "ends_at_s" => 120, "power_w" => 0}
      ]
    }

    c = %{battery(initial: 8, reserve: 8, generation: generation) | "capacity_wh" => 10}
    assert {:ok, report} = run([], stop: 120, idle_load: 180, configuration: c, steps: [50, 17])
    assert energy(report)["status"] == "violated"
    assert report["attitude_planning"]["horizon_coverage"]["status"] == "supported"

    for l <- levels(report) do
      assert_in_delta l["final_state"]["energy_wh"], 7, 1.0e-10
      assert_in_delta l["final_state"]["curtailed_wh"], 1, 1.0e-10
      assert Enum.any?(l["samples"], &(&1["epoch_s"] == 60))
      assert l["first_issue"]["scope"] == "terminal"
    end
  end

  test "candidate must pay both acquisition and terminal maneuver energy" do
    r = request("r", angle: 90)
    assert {:ok, report} = run([r], motion: 3600, initial: 35, reserve: 10)

    assert length(report["activities"]) == 1

    for l <- levels(report), do: assert_in_delta(l["final_state"]["energy_wh"], 12, 1.0e-8)
    assert report["remaining_resource_budgets"]["a"]["tokens"] == 9

    assert {:ok, report} = run([r], motion: 3600, initial: 30, reserve: 10)
    assert report["activities"] == []
    [decision] = report["selection_decisions"]
    assert decision["reason"] == "planning_start_grid_infeasible"

    assert hd(decision["attitude_assessment"]["attempts"])["reason"] ==
             ":resource_feasibility_violated"

    assert energy(report)["status"] == "supported"
    for l <- levels(report), do: assert(l["final_state"]["energy_wh"] == 30)
  end

  test "insertion replays successors instead of checking only the inserted activity" do
    future = request("future", start: 80, stop: 95, duration: 15, value: 100)
    earlier = request("earlier", start: 20, stop: 35, duration: 15)

    assert {:ok, report} =
             run([earlier, future], stop: 120, active_load: 3600, initial: 25, reserve: 5)

    assert Enum.map(report["activities"], & &1["request_id"]) == ["future"]
    d = Enum.find(report["selection_decisions"], &(&1["request_id"] == "earlier"))
    resource = hd(d["attitude_assessment"]["attempts"])["resource_checks"]
    assert resource["status"] == "violated"

    for l <- hd(resource["models"])["levels"],
        do: assert(l["first_issue"]["scope"] == "activity:future")

    for l <- levels(report), do: assert_in_delta(l["final_state"]["energy_wh"], 10, 1.0e-9)
  end

  test "unknown generation or missing loads stop propagation and preserve the uncovered suffix" do
    gap = %{
      "kind" => "piecewise_constant",
      "intervals" => [%{"starts_at_s" => 0, "ends_at_s" => 20, "power_w" => 0}]
    }

    for opts <- [
          [generation: gap],
          [idle_load: :null],
          [configuration: put_in(battery(), ["phase_load_w"], %{})]
        ] do
      assert {:ok, report} = run([], opts)
      assert energy(report)["status"] == "unknown"

      for l <- levels(report) do
        assert l["final_state"] == :null
        assert l["uncovered_intervals"] != []
        assert l["evaluated_through_s"] < 50
      end
    end

    assert {:ok, report} = run([request("r")], generation: gap)
    assert report["activities"] == []
    assert energy(report)["status"] == "unknown"
  end

  test "idle reserve failure is reported even with no selected requests" do
    assert {:ok, report} = run([], idle_load: 360, initial: 12, reserve: 8)
    assert energy(report)["status"] == "violated"
    assert report["attitude_planning"]["planning_status"] == "violated"

    for l <- levels(report) do
      assert l["uncovered_intervals"] == []
      assert l["first_issue"]["starts_at_s"] <= 40
      assert l["first_issue"]["ends_at_s"] > 40
      assert l["final_state"]["energy_wh"] > 6.99
    end
  end

  test "integration interval limits stay unknown and callback budgets fail closed" do
    assert {:ok, report} = run([], intervals: 2)
    assert energy(report)["status"] == "unknown"
    assert {:error, :resource_evaluation_budget_exhausted} = run([], budget: 1)

    assert {:error, :resource_provider_down} =
             run([], module: Fuel, configuration: %{"fail" => true})
  end

  test "opaque generic model sessions are prepared once and replayed from initial state" do
    assert {:ok, report} = run([request("r")], module: Fuel, configuration: %{}, steps: [7, 3])
    assert_receive {:prepared, token}
    refute_receive {:prepared, _}
    assert_receive {:stepped, ^token}
    for l <- levels(report), do: assert_in_delta(l["final_state"]["fuel_kg"], 95, 1.0e-9)
    assert energy(report)["status"] == "supported"
  end

  test "static consumption cannot double count a managed dynamic resource" do
    assert {:error, {:invalid_mission_analysis, message}} =
             run([request("r", costs: %{"energy_wh" => 1})])

    assert message =~ "overlaps static cost energy_wh"
  end

  test "an idle asset without resource declarations keeps the fleet result unknown" do
    p = policy([], [])
    b = %{asset() | id: "b"}

    p = %{
      p
      | assets: Map.put(p.assets, "b", p.assets["a"]),
        horizon: %{
          p.horizon
          | terminals: Map.put(p.horizon.terminals, "b", p.horizon.terminals["a"])
        },
        path_constraints: %{
          p.path_constraints
          | assets: Map.put(p.path_constraints.assets, "b", p.path_constraints.assets["a"])
        }
    }

    assert {:ok, report} = run([], assets: [asset(), b], policy: p)
    assert report["attitude_planning"]["horizon_coverage"]["status"] == "supported"
    assert energy(report)["status"] == "unknown"
    assert energy(report)["assets"]["a"]["status"] == "supported"
    assert energy(report)["assets"]["b"]["reason"] == "resource_configuration_missing"
  end

  test "a violation on any integration cadence vetoes resource support" do
    assert {:ok, report} =
             run([],
               module: Fuel,
               configuration: %{"nonlinear" => true, "reserve" => 55},
               steps: [50, 1]
             )

    [model] = energy(report)["assets"]["a"]["models"]
    assert model["status"] == "violated"
    assert model["resolution_status"] == "changes_across_tested_steps"
    assert Enum.map(model["levels"], & &1["status"]) == ["violated", "supported"]
  end

  test "generic margins cannot silently change units during a replay" do
    assert {:error, {:invalid_mission_analysis, message}} =
             run([], module: Fuel, configuration: %{"switch_units" => true})

    assert message =~ "margin units changed"
  end

  test "explicit unknown battery parameters stay unknown instead of acquiring defaults" do
    for key <- ~w(initial_wh capacity_wh reserve_wh charge_efficiency discharge_efficiency) do
      c = Map.put(battery(), key, :null)
      assert {:ok, report} = run([], configuration: c)
      assert energy(report)["status"] == "unknown"
      for l <- levels(report), do: assert(l["final_state"] == :null)
    end
  end

  test "a known violation cannot hide unknown dynamics and fabricate a final resource state" do
    assert {:ok, report} =
             run([], module: Fuel, configuration: %{"reserve" => 200, "unknown" => true})

    assert energy(report)["status"] == "violated"

    for l <- levels(report) do
      assert l["final_state"] == :null
      assert l["uncovered_intervals"] != []
      assert l["evaluated_through_s"] == 0
    end
  end

  test "contact searches are reused only for the same sampler and horizon" do
    alias Orbital.MissionAnalysis.Resource.Runner
    a = asset()
    p = policy([], module: Fuel, configuration: %{"contact" => "unknown"})
    resource = Runner.prepare(p.resources, %{a.id => a}, %{}, %{}, nil)
    initial = %{resource: resource}
    sampler = fn _, t -> {:ok, state(t)} end
    other = fn asset, t -> sampler.(asset, t + 1) end

    assess = fn policy, f, cache ->
      {:ok, %{"status" => "unknown"}, next} = Runner.assess(a, [], policy, f, cache)
      next
    end

    cache = assess.(p, sampler, initial)
    assert_receive {:contact_source, _}
    cache = assess.(p, other, cache)
    assert_receive {:contact_source, _}
    cache = assess.(p, sampler, cache)
    refute_received {:contact_source, _}

    assess.(
      policy([], stop: 45, module: Fuel, configuration: %{"contact" => "unknown"}),
      sampler,
      cache
    )

    assert_receive {:contact_source, _}
  end

  test "contact callback failures abort while unknown sources preserve independent resource violations" do
    assert {:error, :contact_provider_down} =
             run([], module: Fuel, configuration: %{"contact" => "error"})

    assert {:ok, report} = run([], module: Fuel, configuration: %{"contact" => "unknown"})
    assert energy(report)["status"] == "unknown"

    assert_receive {:contact_source,
                    %{"evaluation" => "planning_runtime_state_sampler", "asset_id" => "a"}}

    p = policy([], module: Fuel, configuration: %{"contact" => "unknown"})
    [first] = p.resources.assets["a"]
    second = %{first | id: "independent", configuration: %{"reserve" => 200}}
    resources = %{p.resources | assets: %{"a" => [first, second]}}
    assert {:ok, report} = run([], policy: %{p | resources: resources})
    assert energy(report)["status"] == "violated"
    models = energy(report)["assets"]["a"]["models"]
    assert Enum.map(models, & &1["status"]) == ["unknown", "violated"]
  end
end
