defmodule Orbital.Campaign.CandidateRefresh.RunnerTest do
  use ExUnit.Case, async: false

  @policy_module_names %{
    Orbital.Events.EventDetectors.AccessWindows => "access_windows",
    Orbital.Astro.AccessGeometry => "access_geometry",
    Orbital.Events.EventDetectors.Eclipses => "eclipses",
    Orbital.Astro.Environment.ExponentialAtmosphereProvider => "exponential_atmosphere_provider",
    Orbital.Astro.Propagators.J2Drag => "j2_drag",
    Orbital.Astro.Propagators.J2 => "j2",
    Orbital.Astro.ForceModels.AtmosphericDrag => "atmospheric_drag"
  }

  alias Orbital.Campaign.CandidateRefresh

  alias Orbital.Campaign.CandidateRefresh.{
    Build,
    BuildGroundNetwork,
    BuildRefreshId,
    ExecutionPolicy,
    SourceObjectives
  }

  alias Orbital.Astro.Environment.ExponentialAtmosphereProvider

  alias Orbital.Events.EventDetectors.{AccessWindows, Eclipses}
  alias Orbital.Astro.ForceModels.AtmosphericDrag
  alias Orbital.Astro.Propagators.J2
  alias Orbital.Astro.Propagators.J2Drag
  alias Orbital.Astro.AccessGeometry
  alias Orbital.Studies.ResultSet

  @generated_at ~U[2026-05-14 00:00:00Z]

  test "runs the fixed offline bundle and binds its captured policy into identity" do
    input = refresh()
    accepted_state = input["accepted_planning_state"]

    assert {:ok, artifact} = CandidateRefresh.run(input, generated_at: @generated_at)

    policy =
      get_in(artifact, ["assumptions", "model_assumptions", ExecutionPolicy.reserved_key()])

    report = artifact["candidate_refresh_execution"]

    assert :ok = ExecutionPolicy.validate_serialized(policy)
    assert policy["policy_fingerprint"] == report["policy_fingerprint"]
    assert report["bundle_id"] == ExecutionPolicy.bundle_id()
    assert report["execution_mode"] == "offline_deterministic"
    assert report["snapshot_id"] == artifact["snapshot_id"]
    assert report["model_limits"] == ExecutionPolicy.model_limits()

    assert artifact["accepted_planning_state"]["accepted_at"] == accepted_state["accepted_at"]
    assert artifact["accepted_planning_state"]["snapshot_id"] == accepted_state["snapshot_id"]

    assert get_in(artifact, ["provenance", "accepted_planning_state", "accepted_at"]) ==
             accepted_state["accepted_at"]

    assert get_in(artifact, ["provenance", "accepted_planning_state", "snapshot_id"]) ==
             accepted_state["snapshot_id"]

    assert get_in(artifact, ["provenance", "accepted_planning_state", "provenance"]) ==
             accepted_state["provenance"]

    assert artifact["freshness_report"]["accepted_at"] == accepted_state["accepted_at"]

    assert report["external_validation"] == %{
             "case_id" => "orekit_13_1_7_leo_j2_drag_access_eclipse",
             "validation_scope" => "exact_case_only",
             "status" => "referenced_not_evaluated_by_runner"
           }

    assert artifact["refreshed_windows"]["target_visibility_windows"] == []
    assert Enum.all?(artifact["candidate_activities"], &(&1["type"] == "downlink"))

    assert report["counts"]["candidate_activity_count"] ==
             length(artifact["candidate_activities"])

    assert report["counts"]["access_window_count"] ==
             length(artifact["refreshed_windows"]["access_windows"])

    assert report["counts"]["eclipse_interval_count"] ==
             length(artifact["refreshed_windows"]["eclipse_intervals"])

    assert {:ok, %{"status" => "pass"}} = Orbital.Artifact.Catalog.validate(artifact)
  end

  test "preserves shared-search brackets and state-source provenance on regenerated access" do
    assert {:ok, artifact} = CandidateRefresh.run(refresh(), generated_at: @generated_at)
    assert [window | _] = artifact["refreshed_windows"]["access_windows"]
    assumptions = window["assumptions"]
    assert assumptions["boundary_refinement"] == "shared_scalar_bisection"
    search = assumptions["event_search"]
    assert search["status"] == "complete_under_search_policy"
    assert search["controls"]["time_tolerance_s"] == 1.0e-6
    assert search["source"]["provenance"]["evaluation"] == "cubic_hermite_sample_interpolant"

    for edge <- ["start_boundary", "end_boundary"],
        boundary = search["product"][edge],
        boundary["kind"] == "estimated_event" do
      assert boundary["bracket_end_s"] - boundary["bracket_start_s"] <= 1.0e-6
    end

    assert assumptions["confidence"] == "estimated_condition_window"
  end

  test "is deterministic for the same input and generated_at and invariant to declared list order" do
    input =
      refresh()
      |> Map.put("targets", [%{"id" => "target_b"}, %{"id" => "target_a"}])
      |> Map.put("prior_candidate_activities", [
        %{"id" => "prior_b", "type" => "downlink", "scenario_id" => "scenario_a"},
        %{"id" => "prior_a", "type" => "downlink", "scenario_id" => "scenario_a"}
      ])

    reversed =
      input
      |> Map.update!("targets", &Enum.reverse/1)
      |> Map.update!("prior_candidate_activities", &Enum.reverse/1)

    assert {:ok, left} = CandidateRefresh.run(input, generated_at: @generated_at)
    assert {:ok, same} = CandidateRefresh.run(input, generated_at: @generated_at)
    assert {:ok, right} = CandidateRefresh.run(reversed, generated_at: @generated_at)

    assert left == same
    assert left == right
  end

  test "state, ballistic properties, and station geometry bind policy fingerprint and refresh id" do
    assert {:ok, base} = CandidateRefresh.run(refresh(), generated_at: @generated_at)

    changed_state =
      update_in(
        refresh(),
        [
          "accepted_planning_state",
          "spacecraft_states",
          Access.at(0),
          "state_vector",
          "position_km"
        ],
        fn [x, y, z] -> [x + 1.0, y, z] end
      )

    changed_ballistics = put_in(refresh(), ["spacecraft", "drag_area_m2"], 2.5)
    changed_station = put_in(refresh(), ["ground_station", "longitude_deg"], 1.0)

    for changed <- [changed_state, changed_ballistics, changed_station] do
      assert {:ok, artifact} = CandidateRefresh.run(changed, generated_at: @generated_at)
      refute fingerprint(artifact) == fingerprint(base)
      refute artifact["refresh_id"] == base["refresh_id"]
    end
  end

  test "accepted_at binds captured refresh, freshness, and executable identity" do
    accepted_at = "2026-05-13T23:59:59Z"
    changed_input = put_in(refresh(), ["accepted_planning_state", "accepted_at"], accepted_at)

    assert {:ok, base} = CandidateRefresh.run(refresh(), generated_at: @generated_at)
    assert {:ok, changed} = CandidateRefresh.run(changed_input, generated_at: @generated_at)

    base_policy = execution_policy(base)
    changed_policy = execution_policy(changed)

    assert changed["snapshot_id"] == base["snapshot_id"]

    assert get_in(changed_policy, [
             "refresh_identity_input",
             "accepted_planning_state",
             "accepted_at"
           ]) ==
             accepted_at

    assert changed["accepted_planning_state"]["accepted_at"] == accepted_at

    assert get_in(changed, ["provenance", "accepted_planning_state", "accepted_at"]) ==
             accepted_at

    assert changed["freshness_report"]["accepted_at"] == accepted_at
    assert changed["freshness_report"]["accepted_snapshot_age_s"] == 1.0

    refute changed_policy["policy_fingerprint"] == base_policy["policy_fingerprint"]
    refute changed["refresh_id"] == base["refresh_id"]
    assert changed["candidate_refresh_execution"]["refresh_id"] == changed["refresh_id"]
  end

  test "refresh ids do not depend on the BEAM digests of the executable modules" do
    assert {:ok, artifact} = CandidateRefresh.run(refresh(), generated_at: @generated_at)
    policy = execution_policy(artifact)

    other_digests =
      Map.new(policy["executable_beam_digests"], fn {name, _digest} ->
        {name, String.duplicate("0", 32)}
      end)

    refute other_digests == policy["executable_beam_digests"]

    assert refresh_id_for_policy(Map.put(policy, "executable_beam_digests", other_digests)) ==
             refresh_id_for_policy(policy)
  end

  test "provider or detector drift changes canonical material and is rejected as a captured policy" do
    assert {:ok, artifact} = CandidateRefresh.run(refresh(), generated_at: @generated_at)
    policy = execution_policy(artifact)
    base_refresh_id = refresh_id_for_policy(policy)

    for path <- [
          ["provider_revisions", "atmosphere"],
          ["access", "source_revision"],
          ["eclipse", "source_revision"]
        ] do
      tampered = put_in(policy, path, "tampered-revision")
      refute ExecutionPolicy.fingerprint(tampered) == policy["policy_fingerprint"]

      tampered =
        Map.put(tampered, "policy_fingerprint", ExecutionPolicy.fingerprint(tampered))

      refute refresh_id_for_policy(tampered) == base_refresh_id
      assert {:error, _reason} = ExecutionPolicy.validate_serialized(tampered)

      assert {:error, {:candidate_refresh_execution_failed, :capture_policy, _reason}} =
               CandidateRefresh.run(
                 refresh()
                 |> Map.drop(["spacecraft", "ground_station"])
                 |> Map.put("execution_policy", tampered),
                 generated_at: @generated_at
               )
    end
  end

  test "zero regenerated events and zero candidates are valid" do
    input =
      refresh()
      |> put_in(["ground_station", "latitude_deg"], 90.0)
      |> put_in(["ground_station", "minimum_elevation_deg"], 90.0)
      |> put_in(["remaining_horizon", "ends_at_s"], 10.0)

    assert {:ok, artifact} = CandidateRefresh.run(input, generated_at: @generated_at)
    assert artifact["candidate_activities"] == []
    assert artifact["refreshed_windows"]["access_windows"] == []
    assert artifact["candidate_refresh_execution"]["counts"]["access_window_count"] == 0
    assert {:ok, _report} = Orbital.Artifact.Catalog.validate(artifact)
  end

  test "input contract and physical-boundary failures are typed and atomic" do
    cases = [
      Map.delete(refresh(), "accepted_planning_state"),
      put_in(refresh(), ["accepted_planning_state", "spacecraft_states"], []),
      update_in(refresh(), ["accepted_planning_state", "spacecraft_states"], fn [state] ->
        [state, Map.put(state, "spacecraft_id", "sat_b")]
      end),
      put_in(refresh(), ["spacecraft", "spacecraft_id"], "sat_b"),
      put_in(
        refresh(),
        ["accepted_planning_state", "spacecraft_states", Access.at(0), "frame"],
        "itrf"
      ),
      put_in(
        refresh(),
        ["accepted_planning_state", "spacecraft_states", Access.at(0), "epoch", "time_scale"],
        "utc"
      ),
      put_in(refresh(), ["remaining_horizon", "starts_at_s"], 1.0),
      put_in(refresh(), ["remaining_horizon", "output_step_s"], 60.0),
      put_in(refresh(), ["remaining_horizon", "ends_at_s"], 0.0),
      put_in(refresh(), ["remaining_horizon", "ends_at_s"], 86_401.0),
      put_in(refresh(), ["spacecraft", "dry_mass_kg"], -1.0),
      put_in(refresh(), ["spacecraft", "drag_coefficient"], 6.0),
      put_in(refresh(), ["ground_station", "latitude_deg"], 91.0)
    ]

    for invalid <- cases do
      result = CandidateRefresh.run(invalid, generated_at: @generated_at)
      assert {:error, {:candidate_refresh_execution_failed, :validate_input, _reason}} = result
      refute match?({:ok, %{"artifact_type" => "candidate_refresh"}}, result)
    end
  end

  test "rejects maneuvers, reserved collisions, custom modules, campaign providers, and network access" do
    cases = [
      put_in(refresh(), ["accepted_planning_state", "maneuver_execution_deltas"], [
        %{
          "activity_id" => "burn_a",
          "status" => "completed",
          "source" => %{"system" => "ops"},
          "provenance" => %{"trust_boundary" => "operator_supplied"},
          "quality" => %{"level" => "accepted"}
        }
      ]),
      put_in(
        refresh(),
        ["model_assumptions", ExecutionPolicy.reserved_key()],
        %{"collision" => true}
      ),
      put_in(
        refresh(),
        ["model_assumptions", ExecutionPolicy.evidence_key()],
        %{"collision" => true}
      ),
      Map.put(refresh(), "candidate_refresh_execution", %{}),
      Map.put(refresh(), "propagator", "Arbitrary.Propagator"),
      Map.put(refresh(), "campaign_environment", %{"provider" => "campaign"}),
      Map.put(refresh(), "network_access", true)
    ]

    for invalid <- cases do
      assert {:error, {:candidate_refresh_execution_failed, :validate_input, _reason}} =
               CandidateRefresh.run(invalid, generated_at: @generated_at)
    end
  end

  test "rejects duplicate aliases and conflicting ground-network geometry" do
    duplicate_aliases = Map.put(refresh(), "station", refresh()["ground_station"])

    conflicting_geometry =
      Map.put(refresh(), "ground_network", [
        refresh()["ground_station"]
        |> Map.put("longitude_deg", 20.0)
      ])

    for invalid <- [duplicate_aliases, conflicting_geometry] do
      assert {:error, {:candidate_refresh_execution_failed, :validate_input, _reason}} =
               CandidateRefresh.run(invalid, generated_at: @generated_at)
    end
  end

  test "public JSON boundary rejects lossy values, unsupported keys, and improper lists" do
    improper = ["valid" | "not-a-list"]

    invalid_values = [
      self(),
      fn -> :ok end,
      make_ref(),
      <<1::size(1)>>,
      %URI{scheme: "https", host: "example.test"},
      improper,
      {1.0, 2.0, 3.0},
      :atom_value,
      Integer.pow(10, 301)
    ]

    for value <- invalid_values do
      assert {:error, _reason} = ExecutionPolicy.normalize_json_input(%{"value" => value})

      assert {:error, {:candidate_refresh_execution_failed, :validate_input, _reason}} =
               CandidateRefresh.run(Map.put(refresh(), "audit_value", value),
                 generated_at: @generated_at
               )
    end

    assert {:error, _reason} = ExecutionPolicy.normalize_json_input(%{1 => "unsupported"})
  end

  test "rejects atom/string key collapse before normalization even when values agree" do
    for value <- [
          %{
            :bundle_id => ExecutionPolicy.bundle_id(),
            "bundle_id" => ExecutionPolicy.bundle_id()
          },
          %{:bundle_id => "one", "bundle_id" => "two"}
        ] do
      assert {:error, {:duplicate_normalized_key, "$", "bundle_id"}} =
               ExecutionPolicy.normalize_json_input(value)

      assert {:error, _reason} = ExecutionPolicy.validate_request(value)
    end

    assert {:error, {:duplicate_aliases, :bundle_id}} =
             ExecutionPolicy.validate_request(%{
               "bundle" => ExecutionPolicy.bundle_id(),
               "bundle_id" => ExecutionPolicy.bundle_id()
             })
  end

  test "bounds public normalization depth, collections, bytes, byte work, and visited terms" do
    deeply_nested = Enum.reduce(1..34, "leaf", fn _index, acc -> %{"child" => acc} end)
    oversized_list = List.duplicate(0, 10_001)
    oversized_map = Map.new(1..10_001, &{"key_#{&1}", &1})
    oversized_key = String.duplicate("k", 513)
    oversized_binary = String.duplicate("v", 1_048_577)
    excessive_byte_work = List.duplicate(String.duplicate("v", 1_000_000), 5)

    visited_terms =
      List.duplicate(
        Map.new(1..10, &{"field_#{&1}", &1}),
        5_000
      )

    bounded_cases = [
      {deeply_nested, :max_depth},
      {oversized_list, :max_list_size},
      {oversized_map, :max_map_size},
      {%{oversized_key => "value"}, :max_key_bytes},
      {%{"value" => oversized_binary}, :max_binary_bytes},
      {excessive_byte_work, :max_total_byte_work},
      {visited_terms, :max_visited_terms}
    ]

    for {value, limit} <- bounded_cases do
      assert {:error, {:normalization_limit_exceeded, path, ^limit, maximum}} =
               ExecutionPolicy.normalize_json_input(value)

      assert is_binary(path)
      assert is_integer(maximum) and maximum > 0
    end

    assert {:error, {:candidate_refresh_execution_failed, :validate_input, reason}} =
             CandidateRefresh.run(Map.put(refresh(), "nested", deeply_nested),
               generated_at: @generated_at
             )

    assert match?({:normalization_limit_exceeded, _, :max_depth, 32}, reason)
  end

  test "reports unsupported options deterministically independent of keyword order" do
    expected =
      {:error,
       {:candidate_refresh_execution_failed, :validate_input,
        {:unsupported_options, [:alpha, :zeta]}}}

    assert CandidateRefresh.run(refresh(), zeta: 1, alpha: 2) == expected
    assert CandidateRefresh.run(refresh(), alpha: 2, zeta: 1) == expected
  end

  test "rejects conflicting secondary snapshot, epoch, and horizon projections" do
    conflicting_snapshot =
      put_in(
        refresh(),
        ["accepted_planning_state", "spacecraft_states", Access.at(0), "metadata"],
        %{"snapshot_id" => "snapshot_other"}
      )

    conflicting_horizon =
      Map.put(refresh(), :mission_state, %{
        current_epoch_s: 0.0,
        remaining_horizon: %{
          starts_at_s: 0.0,
          ends_at_s: 610.0,
          output_step_s: 10.0
        }
      })

    conflicting_epoch =
      put_in(refresh(), ["accepted_planning_state", "current_epoch_s"], 10.0)

    for invalid <- [conflicting_snapshot, conflicting_horizon, conflicting_epoch] do
      assert {:error,
              {:candidate_refresh_execution_failed, :validate_input,
               {:conflicting_identity_projection, _field}}} =
               CandidateRefresh.run(invalid, generated_at: @generated_at)
    end
  end

  test "canonical atmosphere evaluator derives products only from captured policy capability" do
    assert {:ok, artifact} = CandidateRefresh.run(refresh(), generated_at: @generated_at)
    policy = execution_policy(artifact)
    atmosphere = policy["environment"]["atmosphere_provider"]
    capability = atmosphere["capability"]

    assert atmosphere["evaluation_api"] == "fetch_captured/3"

    assert atmosphere["module"] in policy["module_allowlist"]

    assert {:ok, product} =
             ExponentialAtmosphereProvider.fetch_captured(
               :atmosphere_density,
               capability,
               altitude_km: 400.0
             )

    assert product["provider_id"] == capability["id"]
    assert product["model"] == capability["model"]
    assert product["density_kg_m3"] == capability["parameters"]["reference_density_kg_m3"]
  end

  test "captured policy binds executable BEAM identities and rejects restore-safe hot reload drift" do
    assert {:ok, artifact} = CandidateRefresh.run(refresh(), generated_at: @generated_at)
    policy = execution_policy(artifact)
    fingerprint = policy["policy_fingerprint"]

    captured_atmosphere =
      policy["environment"]["atmosphere_provider"]["capability"]

    changed_atmosphere = """
    def capabilities, do: #{inspect(captured_atmosphere, limit: :infinity, printable_limit: :infinity)}
    def configured_capability(_opts), do: {:ok, capabilities()}
    def id, do: "exponential_atmosphere_provider"
    def fetch_captured(:atmosphere_density, _capability, _opts),
      do: {:ok, %{"density_kg_m3" => 1.0e-6}}
    """

    modules = [
      {ExponentialAtmosphereProvider, changed_atmosphere},
      {J2Drag, "def hot_reload_probe, do: :changed_integrator"},
      {J2, "def hot_reload_probe, do: :changed_j2_force"},
      {AtmosphericDrag, "def hot_reload_probe, do: :changed_drag_force"},
      {AccessWindows, "def hot_reload_probe, do: :changed_access_detector"},
      {AccessGeometry,
       "def legacy_sphere_assumptions(), do: %{geometry_model: :simplified_spherical_earth_rotation, " <>
         "earth_rotation_rate_rad_s: 7.2921150e-5, interpolation: :sample_based, " <>
         "refraction: :none, terrain_mask: :none}\n" <>
         "def hot_reload_probe, do: :changed_access_geometry"},
      {Eclipses, "def hot_reload_probe, do: :changed_eclipse_detector"}
    ]

    assert :ok = ExecutionPolicy.verify_executable_modules(policy)

    assert policy["executable_beam_digests"]
           |> Map.keys()
           |> Enum.sort() == Enum.sort(policy["module_allowlist"])

    assert MapSet.new(policy["module_allowlist"]) ==
             MapSet.new(~w(
               access_geometry
               central_body
               environment
               constant_earth_rotation_provider
               exponential_atmosphere_provider
               analytic_sun
               environment.provider
               epoch
               access_windows
               eclipses
               conical_eclipses
               shadow_geometry
               solar_geometry
               bracketed_root
               boundary_root
               stage_positions
               ephemeris_time
               sampled_boundary
               hermite
               time_scale
               leap_seconds
               event_timing
               event_search
               events.products
               event_search.source
               event_search.function
               event_search.context
               arguments
               artifact.json_safety
               atmospheric_drag
               frame
               surface_site
               j2
               j2_drag
               scenario
               spacecraft
               state_vector
               vector3
             ))

    for {module, changed_body} <- modules do
      module_name = Map.fetch!(@policy_module_names, module)

      with_hot_reloaded_module(module, changed_body, fn ->
        assert policy["policy_fingerprint"] == fingerprint

        assert {:error, {:execution_policy_drift, {:executable_beam_digest, ^module_name}}} =
                 ExecutionPolicy.verify_executable_modules(policy)

        recapture_input =
          Map.take(
            policy,
            ~w(spacecraft ground_station initial_state coverage refresh_identity_input)
          )

        recaptured_result = ExecutionPolicy.capture(recapture_input)

        assert match?({:ok, _policy}, recaptured_result),
               "expected #{inspect(module)} recapture to succeed, got: #{inspect(recaptured_result)}"

        {:ok, recaptured} = recaptured_result
        # The fingerprint identifies declared policy data only; code drift is carried
        # by the captured beam digests, not by policy identity.
        assert ExecutionPolicy.fingerprint(recaptured) == fingerprint

        refute ExecutionPolicy.serialize(recaptured)["executable_beam_digests"] ==
                 policy["executable_beam_digests"]

        assert :ok = ExecutionPolicy.verify_executable_modules(recaptured)

        if module == ExponentialAtmosphereProvider do
          assert {:ok, %{"density_kg_m3" => 1.0e-6}} =
                   ExponentialAtmosphereProvider.fetch_captured(
                     :atmosphere_density,
                     captured_atmosphere,
                     altitude_km: 400.0
                   )

          fixed_policy_input =
            refresh()
            |> Map.drop(["spacecraft", "ground_station"])
            |> Map.put("execution_policy", policy)

          assert {:error,
                  {:candidate_refresh_execution_failed, :capture_policy,
                   {:execution_policy_drift, {:executable_beam_digest, ^module_name}}}} =
                   CandidateRefresh.run(fixed_policy_input, generated_at: @generated_at)
        end
      end)

      assert :ok = ExecutionPolicy.verify_executable_modules(policy)
    end
  end

  test "transitive access-geometry reload is rejected atomically under a captured policy" do
    parent = self()

    runner_pid =
      spawn(fn ->
        receive do
          :run ->
            send(
              parent,
              {:runner_result, CandidateRefresh.run(refresh(), generated_at: @generated_at)}
            )
        end
      end)

    on_exit(fn ->
      :erlang.trace_pattern(
        {Orbital.Events.Events.Products, :legacy_spherical_access, 2},
        false,
        [:local]
      )

      if Process.alive?(runner_pid) do
        :erlang.trace(runner_pid, false, [:all])
        :erlang.resume_process(runner_pid)
        Process.exit(runner_pid, :kill)
      end
    end)

    # trace_pattern only matches loaded modules; do not depend on test order.
    {:module, Orbital.Events.Events.Products} = Code.ensure_loaded(Orbital.Events.Events.Products)

    assert :erlang.trace_pattern(
             {Orbital.Events.Events.Products, :legacy_spherical_access, 2},
             true,
             [
               :local
             ]
           ) >= 1

    assert 1 = :erlang.trace(runner_pid, true, [:call])
    send(runner_pid, :run)

    assert_receive {:trace, ^runner_pid, :call,
                    {Orbital.Events.Events.Products, :legacy_spherical_access, _arguments}},
                   5_000

    assert true = :erlang.suspend_process(runner_pid)

    module_name = "access_geometry"

    with_hot_reloaded_module(AccessGeometry, "def hot_reload_probe, do: :changed_geometry", fn ->
      assert true = :erlang.resume_process(runner_pid)

      assert_receive {:runner_result,
                      {:error,
                       {:candidate_refresh_execution_failed, :detect_ground_station_access,
                        {:execution_policy_drift, {:executable_beam_digest, ^module_name}}}}},
                     30_000
    end)
  end

  test "post-stage BEAM verification atomically rejects drift introduced after capture" do
    parent = self()
    input = put_in(refresh(), ["remaining_horizon", "ends_at_s"], 86_400.0)

    runner_pid =
      spawn(fn ->
        receive do
          :run ->
            send(
              parent,
              {:runner_result, CandidateRefresh.run(input, generated_at: @generated_at)}
            )
        end
      end)

    on_exit(fn ->
      :erlang.trace_pattern({J2Drag, :propagate_captured, 3}, false, [:local])

      if Process.alive?(runner_pid) do
        :erlang.trace(runner_pid, false, [:all])
        :erlang.resume_process(runner_pid)
        Process.exit(runner_pid, :kill)
      end
    end)

    # trace_pattern only matches loaded modules; do not depend on test order.
    {:module, J2Drag} = Code.ensure_loaded(J2Drag)

    assert :erlang.trace_pattern({J2Drag, :propagate_captured, 3}, true, [:local]) >= 1
    assert 1 = :erlang.trace(runner_pid, true, [:call])
    send(runner_pid, :run)

    assert_receive {:trace, ^runner_pid, :call, {J2Drag, :propagate_captured, _arguments}}, 5_000
    assert true = :erlang.suspend_process(runner_pid)

    module_name = "eclipses"

    with_hot_reloaded_module(Eclipses, "def hot_reload_probe, do: :post_capture_drift", fn ->
      assert true = :erlang.resume_process(runner_pid)

      assert_receive {:runner_result,
                      {:error,
                       {:candidate_refresh_execution_failed, :propagate,
                        {:execution_policy_drift, {:executable_beam_digest, ^module_name}}}}},
                     30_000
    end)
  end

  test "legacy build facade remains exactly equal to the unchanged builder" do
    result_set =
      ResultSet.new!(%{
        study_id: :legacy_study,
        trajectory_results: [],
        event_results: [],
        errors: [],
        assumptions: %{},
        metadata: %{}
      })

    opts = [candidate_refresh: legacy_refresh(), generated_at: @generated_at]
    assert CandidateRefresh.build(result_set, opts) == Build.build(result_set, opts)
  end

  defp refresh do
    %{
      "accepted_planning_state" => accepted_planning_state(),
      "current_epoch_s" => 0.0,
      "remaining_horizon" => %{
        "starts_at_s" => 0.0,
        "ends_at_s" => 600.0,
        "output_step_s" => 10.0
      },
      "spacecraft" => %{
        "spacecraft_id" => "sat_a",
        "scenario_id" => "scenario_a",
        "dry_mass_kg" => 100.0,
        "propellant_mass_kg" => 5.0,
        "drag_area_m2" => 2.0,
        "drag_coefficient" => 2.2
      },
      "ground_station" => %{
        "ground_station_id" => "station_a",
        "latitude_deg" => 0.0,
        "longitude_deg" => 0.0,
        "altitude_km" => 0.0,
        "minimum_elevation_deg" => 5.0
      },
      "constraints" => %{"avoid_eclipse" => true},
      "scoring_policy" => %{
        "contact_value_weight" => 0.5,
        "downlink_rate_mb_s" => 3.0
      },
      "model_assumptions" => %{}
    }
  end

  defp accepted_planning_state do
    %{
      "schema_version" => 1,
      "schema_contract" => "accepted_planning_state.v1",
      "artifact_type" => "accepted_planning_state",
      "snapshot_id" => "snapshot_a",
      "accepted_at" => "2026-05-14T00:00:00Z",
      "spacecraft_states" => [
        %{
          "spacecraft_id" => "sat_a",
          "scenario_id" => "scenario_a",
          "epoch" => %{"seconds_since_j2000" => 0.0, "time_scale" => "tdb"},
          "frame" => "earth_inertial_j2000",
          "state_vector" => %{
            "position_km" => [7_000.0, 0.0, 0.0],
            "velocity_km_s" => [0.0, 7.5, 0.0]
          },
          "source" => %{"system" => "operator_import", "source_id" => "state_a"},
          "provenance" => %{"trust_boundary" => "operator_supplied"},
          "quality" => %{"level" => "accepted"}
        }
      ],
      "maneuver_execution_deltas" => [],
      "source" => %{"system" => "cadence_snapshot", "source_id" => "snapshot_a"},
      "quality" => %{"level" => "planning_accepted"},
      "provenance" => %{"created_by" => "test"}
    }
  end

  defp legacy_refresh do
    %{
      "accepted_planning_state" => %{
        "snapshot_id" => "snapshot_a",
        "accepted_at" => "2026-05-14T00:00:00Z",
        "spacecraft_states" => [%{"spacecraft_id" => "sat_a", "scenario_id" => "scenario_a"}],
        "maneuver_execution_deltas" => [],
        "source" => %{"system" => "test"},
        "quality" => %{"level" => "accepted"},
        "provenance" => %{"created_by" => "test"}
      },
      "current_epoch_s" => 0.0,
      "remaining_horizon" => %{
        "starts_at_s" => 0.0,
        "ends_at_s" => 600.0,
        "output_step_s" => 60.0
      }
    }
  end

  defp execution_policy(artifact) do
    get_in(artifact, ["assumptions", "model_assumptions", ExecutionPolicy.reserved_key()])
  end

  defp fingerprint(artifact), do: execution_policy(artifact)["policy_fingerprint"]

  defp refresh_id_for_policy(policy) do
    refresh =
      Map.put(legacy_refresh(), "model_assumptions", %{
        ExecutionPolicy.reserved_key() => policy
      })

    BuildRefreshId.build(
      refresh,
      :identity_probe,
      &BuildGroundNetwork.build/1,
      &SourceObjectives.objectives/1
    )
  end

  defp with_hot_reloaded_module(module, changed_body, fun) do
    assert {^module, original_beam, beam_path} = :code.get_object_code(module)
    restore = fn -> restore_module!(module, original_beam, beam_path) end
    on_exit(restore)
    compiler_options = Code.compiler_options()

    try do
      Code.compiler_options(ignore_module_conflict: true)

      Code.compile_string("""
      defmodule #{inspect(module)} do
        #{changed_body}
      end
      """)

      fun.()
    after
      Code.compiler_options(compiler_options)
      restore.()
    end
  end

  defp restore_module!(module, original_beam, beam_path) do
    :code.purge(module)
    assert {:module, ^module} = :code.load_binary(module, beam_path, original_beam)
  end
end
