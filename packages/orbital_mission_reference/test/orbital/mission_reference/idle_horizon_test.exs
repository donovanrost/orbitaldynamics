defmodule Orbital.MissionReference.IdleHorizonTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{Propagators.J2, SphericalScene}
  alias Orbital.Astro.Environment.{CachedEnvironment, SourceBoundProvider}
  alias Orbital.Foundation.{CentralBody, Epoch, Frame, Quaternion, StateVector}
  alias Orbital.MissionAnalysis.Attitude.Horizon
  alias Orbital.MissionAnalysis.Budget
  alias Orbital.MissionAnalysis.Path.{Checks.Angular, Policy, Runner}
  alias Orbital.MissionReference.ReferenceResolution.{RefinedScreen, Standby}
  alias Orbital.Reflector.Path.Checks.ReflectedBeam

  @t 820_500_000.0
  @q {1, 0, 0, 0}

  defmodule UnboundedEnvironment do
    defdelegate at(epoch, data), to: CachedEnvironment
    defdelegate describe(data), to: CachedEnvironment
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
      StateVector.new!({7000.0, 0.0, 0.0}, {0.0, 7.4, 0.0}, Epoch.new!(@t, :utc), scene.frame)

    states =
      Stream.iterate(first, fn s ->
        {:ok, n} = J2.coast(s, scene.body, 30, 30)
        n
      end)
      |> Enum.take(11)

    asset = %{id: "sat", trajectory: %{states: states}, capabilities: %{}}
    {sample, _, lookup} = RefinedScreen.build!([asset], 30, scene, true)
    %{asset: asset, scene: scene, sample: sample, lookup: lookup}
  end

  defp replay(c, opts \\ []) do
    angular = fn kind, axis ->
      %{
        id: kind,
        module: Angular,
        configuration: %{
          "body_axis" => axis,
          "reference" => %{"kind" => kind},
          "minimum_angle_deg" => 0,
          "maximum_angle_deg" => 180
        }
      }
    end

    rules = [
      angular.("sun", [0, 1, 0]),
      angular.("body_limb", opts[:axis] || [1, 0, 0]),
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

    rules = if c.scene.moon, do: rules ++ [angular.("moon_limb", [0, 0, 1])], else: rules
    modes = %{"wait" => %{"optical_behavior" => opts[:behavior] || "blocked_by_assumption"}}

    path =
      Policy.new!(
        %{"sat" => %{rules: rules, modes: modes, activity_modes: %{}, transition_mode: "wait"}},
        compact_replay: true,
        sample_steps_s: [5, 1, 0.25],
        max_samples_per_segment: opts[:maximum] || 2000,
        max_cached_results: 128,
        max_evaluations: 20000
      )

    runtime = Runner.prepare(path, %{"sat" => c.asset}, %{}, c.scene)

    refinement = %{
      state_at: c.sample,
      limb_lookup: c.lookup,
      screening: RefinedScreen,
      idle_horizon_bounds: Keyword.get(opts, :enabled, true)
    }

    cache = %{
      path: runtime,
      limb_refinement: refinement,
      idle_horizon_source: {c.sample, refinement}
    }

    initial = %{
      epoch: Epoch.new!(@t, :utc),
      quaternion: opts[:initial] || @q,
      angular_velocity_deg_s: {0, 0, 0}
    }

    terminal = %{mode: "wait", quaternion: @q, frame: c.scene.frame}

    terminal =
      if opts[:boundary],
        do: Map.merge(terminal, %{boundary: true, angular_velocity_deg_s: {0, 0, 0}}),
        else: terminal

    h = %{start: initial.epoch, stop: Epoch.new!(@t + 300, :utc), terminals: %{"sat" => terminal}}
    limits = %{initial: initial, max_rate_deg_s: 3, max_accel_deg_s2: 1, settling_s: 2.125}
    policy = %{horizon: h, assets: %{"sat" => limits}, path_constraints: path}
    sampler = if opts[:mismatch], do: fn a, t -> c.sample.(a, t) end, else: c.sample

    activities =
      if opts[:booked],
        do: [
          %{
            "asset_id" => "sat",
            "request_id" => "r",
            "attitude_profile" => [
              %{
                "epoch_s" => @t + 1,
                "quaternion_wxyz" => [1, 0, 0, 0],
                "angular_velocity_inertial_deg_s" => [0, 0, 0]
              }
            ]
          }
        ],
        else: []

    if opts[:fleet] do
      fleet(c, policy, activities, opts)
    else
      {:ok, report, _} = Horizon.finish(%{"sat" => c.asset}, activities, policy, sampler, cache)
      Orbital.MissionAnalysis.ReportData.encode(report["assets"]["sat"])
    end
  end

  defp fleet(c, policy, activities, opts) do
    ids = ~w(a b sat z)
    assets = Map.new(ids, &{&1, %{c.asset | id: &1}})

    {sample, _, lookup, subset} =
      RefinedScreen.projectable!(Map.values(assets), 30, c.scene, true)

    repeat = fn rows -> Map.new(ids, &{&1, rows["sat"]}) end

    path = %{
      policy.path_constraints
      | assets: repeat.(policy.path_constraints.assets),
        reuse_sun_checks: true,
        max_cached_results: 17,
        max_evaluations: opts[:limit] || 50000,
        sample_steps_s: [5]
    }

    policy = %{
      policy
      | assets: repeat.(policy.assets),
        path_constraints: path,
        horizon: %{policy.horizon | terminals: repeat.(policy.horizon.terminals)}
    }

    policy =
      if opts[:switch] do
        wait = %{
          "initial_mode" => "start",
          "hold_mode" => "wait",
          "switch_mode" => "wait",
          "entry_s" => 1,
          "exit_s" => 1,
          "minimum_dwell_s" => 0
        }

        policy |> update_in([:assets, "a"], &Map.put(&1, :wait_policy, wait))
      else
        policy
      end

    local = fn sampler, limb ->
      %{state_at: sampler, limb_lookup: limb, screening: RefinedScreen, idle_horizon_bounds: true}
    end

    refinement = local.(sample, lookup)
    owner = self()

    project = fn id ->
      send(owner, {:project, id})
      shard = subset.({:horizon, [id]})

      fn work ->
        {sampler, _, limb} = shard.()
        result = work.(sampler, local.(sampler, limb))

        case {id, opts[:failure]} do
          {"b", :kill} -> Process.exit(self(), :kill)
          {"b", :timeout} -> Process.sleep(:infinity)
          _ -> result
        end
      end
    end

    cache =
      Runner.begin_horizon(%{
        path: Runner.prepare(path, assets, %{}, c.scene),
        limb_refinement: refinement,
        idle_horizon_source: {sample, refinement},
        horizon_lookahead: {opts[:fleet], project},
        horizon_timeout: if(opts[:failure] == :timeout, do: 100, else: :infinity),
        verification_capture: fn _, id, row ->
          send(owner, {:retained, id})
          row
        end
      })

    Budget.with_stage_times(fn ->
      Budget.run(true, nil, fn ->
        result = Horizon.finish(assets, activities, policy, sample, cache)

        case result do
          {:ok, report, final} ->
            {report, final.path.evaluations, final.path.insertions, final.path.shared_sun,
             final.path.released_assets, Budget.counts()}

          error ->
            {error, Budget.counts()}
        end
      end)
    end)
  end

  test "ordered idle proofs preserve booked and idle evidence, charges and fallback counters",
       c do
    {expected, serial} = replay(c, fleet: 1, booked: true)
    assert serial["idle_horizon_certified"] == 3
    refute_received {:project, _}

    for failure <- [nil, :kill, :timeout] do
      assert {^expected, stages} = replay(c, fleet: 3, booked: true, failure: failure)
      assert stages["idle_horizon_certified"] == 3
      assert stages["horizon_peak_tasks"] == 3
      assert stages["horizon_worker_losses"] == if(failure, do: 1)
      assert stages["horizon_worker_timeouts"] == if(failure == :timeout, do: 1)
      for id <- ~w(a b z), do: assert_received({:project, ^id})
      refute_received {:project, "sat"}
    end
  end

  test "inconclusive preparation samples once and ineligible plans stay inline", c do
    {serial, _} = replay(c, fleet: 1, behavior: "unknown")
    assert {^serial, stages} = replay(c, fleet: 3, behavior: "unknown")
    assert stages["idle_horizon_fallback_input"] == 4
    refute stages["horizon_serial_fallbacks"]
    for id <- ~w(a b sat z), do: assert_received({:project, ^id})

    assert {_, boundary} = replay(c, fleet: 3, boundary: true)
    refute boundary["horizon_peak_tasks"]
    refute_received {:project, _}
    {expected, _} = replay(c, fleet: 1, switch: true)
    assert {^expected, _} = replay(c, fleet: 3, switch: true)
    refute_received {:project, "a"}
    assert_received {:project, "b"}

    refute RefinedScreen.horizon_projector(
             %{limb_lookup: c.lookup, discovery_shard: fn _, _, _, _ -> :bad end},
             c.scene
           )
  end

  test "a tight path limit stops after the same ordered prefix despite speculation", c do
    for workers <- [1, 3] do
      assert {{{:error, :path_evaluation_budget_exhausted}, %{"path" => 10}}, _} =
               replay(c, fleet: workers, limit: 10)

      assert_received {:retained, "a"}
      refute_received {:retained, _}
      refute_received {:DOWN, _, _, _, _}
    end
  end

  test "one enclosure covers settle and hold with their original boundary and cadence counts",
       c do
    actual = replay(c)
    expected = replay(c, enabled: false)
    assert actual["status"] == "supported"
    e = actual["terminal_path_evidence"]

    assert %{"starts_at_s" => @t, "cell_count" => 40, "anchor_step_s" => 30, "rules" => rules} =
             e["idle_horizon_certificate"]

    assert rules["beam"]["method"] == "blocked_by_explicit_assumption"
    assert rules["body_limb"]["lower_clearance_deg"] > 0
    assert rules["sun"]["minimum_margin_deg"] > 0

    for {a, b} <- Enum.zip(e["levels"], expected["terminal_path_evidence"]["levels"]) do
      assert a["tested_sample_count"] == 3
      assert a["certified_skip_count"] + 3 == b["tested_sample_count"]
      assert a["coverage"] == "sampled_and_certified"
    end

    for opts <- [[mismatch: true], [booked: true], [boundary: true], [behavior: "unknown"]] do
      result = replay(c, opts)
      refute result["terminal_path_evidence"]["idle_horizon_certificate"]
      assert result == replay(c, [enabled: false] ++ opts)
    end
  end

  test "unproved environment coverage and unauthenticated anchor sources retain sampled evidence",
       c do
    for input <- [
          %{c | scene: %{c.scene | environment_provider: UnboundedEnvironment}},
          %{c | lookup: fn sampler, scene, query -> c.lookup.(sampler, scene, query) end}
        ] do
      actual = replay(input)
      refute actual["terminal_path_evidence"]["idle_horizon_certificate"]
      assert actual == replay(input, enabled: false)
    end
  end

  test "the original grid must fit, including the extra settle boundary", c do
    for n <- [61, 301, 1201] do
      actual = replay(c, maximum: n)
      assert actual["status"] == "unknown"
      baseline = replay(c, maximum: n, enabled: false)

      errors = fn r ->
        Enum.filter(r["terminal_path_evidence"]["levels"], &(&1["status"] == "unknown"))
      end

      assert errors.(actual) == errors.(baseline)
    end
  end

  test "grazing limb declines the bound and retains first issues on every grid", c do
    angle = 65.65 * :math.pi() / 180

    axis = [
      -:math.cos(angle) * :math.cos(0.159),
      -:math.cos(angle) * :math.sin(0.159),
      :math.sin(angle)
    ]

    # The normal tilts just outside the limb at both ends and grazes it
    # near the middle of the arc.
    for state <- [hd(c.asset.trajectory.states), List.last(c.asset.trajectory.states)] do
      alias Orbital.Foundation.Vector3, as: V
      r = state.position_km

      assert :math.acos(-V.dot(List.to_tuple(axis), r) / V.norm(r)) >
               :math.asin(c.scene.body.equatorial_radius_km / V.norm(r))
    end

    result = replay(c, axis: axis)
    assert result == replay(c, axis: axis, enabled: false)
    assert result["status"] == "violated"

    for level <- result["terminal_path_evidence"]["levels"] do
      t = level["first_issue"]["epoch_s"]
      assert t > @t and t < @t + 300
    end
  end

  test "a moving prefix fails at the same sample before the certified suffix", c do
    q = Quaternion.increment({0, 0, 180})
    actual = replay(c, initial: q)
    baseline = replay(c, initial: q, enabled: false)
    assert actual["status"] == "violated"
    e = actual["terminal_path_evidence"]
    assert e["idle_horizon_certificate"]["starts_at_s"] > @t
    assert e["levels"] == baseline["terminal_path_evidence"]["levels"]
  end

  test "a different settle pose or mode limits the suffix, and angular motion excludes it", c do
    plan = replay(c)["terminal_motion"]
    hold = List.last(plan["phases"])
    settle = Enum.find(plan["phases"], &(&1["kind"] == "settle"))

    for change <- [%{"mode_name" => "other"}, %{"quaternion_wxyz" => [0, 0, 0, 1]}] do
      modified = Map.put(plan, "phases", [Map.merge(settle, change), hold])
      assert {start, _, _} = Standby.stationary_suffix(modified, "wait")
      assert start == @t + 2.125
    end

    for key <- ~w(angular_velocity_inertial_deg_s angular_acceleration_inertial_deg_s2) do
      assert :domain ==
               Standby.stationary_suffix(
                 Map.put(plan, "phases", [Map.put(hold, key, [0, 0, 1])]),
                 "wait"
               )
    end
  end

  test "the Moon is covered by both the idle proof and fixed terminal intervals", c do
    c = Orbital.MissionReference.LunarFixture.attach(c)
    fast = replay(c)
    terminal = replay(c, enabled: false)
    assert fast["status"] == "supported"
    assert fast["status"] == terminal["status"]
    cert = fast["terminal_path_evidence"]["idle_horizon_certificate"]
    assert cert["rules"]["moon_limb"]["lower_clearance_deg"] > 0

    assert Enum.any?(
             terminal["terminal_path_evidence"]["limb_interval_proofs"],
             &(&1["rule_id"] == "moon_limb" and &1["lower_clearance_deg"] > 0)
           )
  end
end
