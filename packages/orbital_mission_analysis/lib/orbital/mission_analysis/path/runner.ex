defmodule Orbital.MissionAnalysis.Path.Runner do
  @moduledoc false
  alias Orbital.MissionAnalysis.Path.{
    Batch,
    Check,
    Checks.Angular,
    Clearance,
    IntervalIndex,
    Policy,
    Result
  }

  alias Orbital.Attitude.Motion
  alias Orbital.MissionAnalysis.Budget
  alias Orbital.MissionAnalysis.Support.ReplayCache
  alias Orbital.Foundation.Pointing
  alias Orbital.Artifact.JsonSafety
  @max_shared_sun_results 8192

  def prepare(nil, _assets, _requests, _context), do: nil

  def prepare(%Policy{} = p, assets, requests, context) do
    request_ids = MapSet.new(Enum.map(requests, & &1.id))

    sessions =
      Enum.reduce(p.assets, %{}, fn {id, a}, sessions ->
        unless Map.has_key?(assets, id),
          do: raise(ArgumentError, "path policy names unknown asset #{id}")

        unless Enum.all?(Map.keys(a.activity_modes), &MapSet.member?(request_ids, &1)),
          do: raise(ArgumentError, "path mode names unknown request")

        Enum.reduce(a.rules, sessions, fn rule, sessions ->
          case rule.module.prepare(assets[id], context, rule.configuration) do
            {:ok, session, assumptions} when is_map(assumptions) ->
              Map.put(sessions, {id, rule.id}, %{
                module: rule.module,
                validate_result: nil,
                admission:
                  if(function_exported?(rule.module, :phase_admission, 1),
                    do: rule.module.phase_admission(session)
                  ),
                session: session,
                assumptions: JsonSafety.normalize_input!(assumptions, "path assumptions")
              })

            {:error, reason} ->
              throw({:path_preparation_failed, id, rule.id, reason})

            _ ->
              raise ArgumentError, "invalid path preparation result"
          end
        end)
      end)

    phase_rules =
      Map.new(p.assets, fn {id, asset} ->
        rules =
          Enum.filter(asset.rules, fn rule ->
            function_exported?(rule.module, :phase_check, 4) and
              (not function_exported?(rule.module, :phase_check_applies?, 1) or
                 rule.module.phase_check_applies?(sessions[{id, rule.id}].session))
          end)

        {id, rules}
      end)

    %{
      phase_rules: phase_rules,
      policy: p,
      sessions: sessions,
      values: %{},
      evaluations: 0,
      insertions: 0,
      shared_sun: nil,
      released_assets: MapSet.new()
    }
  end

  def activity(asset, request, session, start, stop, pointing_at, state_at, cache) do
    replay_path(
      fn ->
        {:activity, asset.id, request.id, start, stop, cache.path.policy.sample_steps_s,
         cache[:interval_proof_index]}
      end,
      cache,
      fn ->
        activity_uncached(asset, request, session, start, stop, pointing_at, state_at, cache)
      end
    )
  end

  defp activity_uncached(asset, request, session, start, stop, pointing_at, state_at, cache) do
    mode =
      case cache.path do
        nil -> nil
        runtime -> get_in(runtime.policy.assets, [asset.id, :activity_modes, request.id])
      end

    descriptor = mode_descriptor(cache.path, asset.id, mode)

    {compatibility, cache} =
      cond do
        cache.path == nil ->
          {:disabled, cache}

        descriptor == nil or not function_exported?(request.model, :activity_mode, 2) ->
          {:unknown, cache}

        true ->
          service_mode(asset, request, descriptor, session, cache)
      end

    case compatibility do
      :disabled ->
        evaluate_path(asset, start, stop, [], "activity", mode, pointing_at, state_at, cache)

      :unknown ->
        {:unknown, :service_mode_unknown,
         %{"status" => "unknown", "reason" => "service_mode_unknown", "scope" => "activity"},
         cache}

      {:ok, %Result{} = result} ->
        # service_mode admitted the fresh callback or returned an admitted cache hit.
        case Result.status(result) do
          "supported" ->
            evaluate_path(asset, start, stop, [], "activity", mode, pointing_at, state_at, cache)

          status ->
            evidence = %{
              "status" => status,
              "scope" => "activity",
              "mode" => descriptor,
              "checks" => result.checks,
              "reason" => "service_mode_incompatible_or_unknown"
            }

            {if(status == "violated", do: :infeasible, else: :unknown),
             :service_mode_incompatible_or_unknown, evidence, cache}
        end

      {:error, reason} ->
        {:error, reason, cache}

      _ ->
        {:error, :invalid_activity_mode_result, cache}
    end
  end

  defp service_mode(asset, request, mode, session, cache) do
    runtime = cache.path
    key = {:service_mode, asset.id, request.id, mode}

    case cached(runtime, asset.id, key) do
      {:ok, response} ->
        {response, cache}

      :error ->
        if runtime.evaluations >= runtime.policy.max_evaluations do
          {{:error, :path_evaluation_budget_exhausted}, cache}
        else
          response = request.model.activity_mode(mode, session)

          response =
            case response do
              {:ok, %Result{} = r} -> {:ok, Result.validate!(r)}
              {:error, reason} -> {:error, reason}
              _ -> {:error, :invalid_activity_mode_result}
            end

          runtime = %{
            runtime
            | insertions: runtime.insertions + 1,
              values: put_cached(runtime, asset.id, key, response),
              evaluations: runtime.evaluations + 1
          }

          {response, %{cache | path: runtime}}
        end
    end
  end

  defp mode_descriptor(nil, _asset, _mode), do: nil

  defp mode_descriptor(runtime, asset, mode) do
    case get_in(runtime.policy.assets, [asset, :modes, mode]) do
      nil -> nil
      parameters -> %{"name" => mode, "parameters" => parameters}
    end
  end

  # A negative witness on any requested mesh rules out the acquisition.
  # Only mode sections have a phase-local clock. Never extrapolate a park
  # departure from a different origin or use a stationary hold certificate
  # on the moving part of a slew.
  def probe(asset, plan, state_at, %{path: %{policy: %{compact_replay: true}} = path} = cache) do
    with %{rules: rules} = config <- path.policy.assets[asset.id],
         rule when not is_nil(rule) <-
           Enum.find(rules, fn r ->
             r.module == Orbital.MissionAnalysis.Path.Checks.Angular and
               path.sessions[{asset.id, r.id}].session.kind == "body_limb"
           end),
         true <-
           Orbital.Astro.Environment.Provider.deterministic?(
             path.sessions[{asset.id, rule.id}].session.scene
           ),
         true <- Enum.any?(plan["phases"], &Map.has_key?(&1, "mode_name")) do
      origin = plan["source_epoch_s"]
      step = Enum.max(path.policy.sample_steps_s)

      Orbital.MissionAnalysis.Budget.time_screen("limb_probe", fn ->
        Enum.reduce_while(plan["phases"], {nil, cache}, fn phase, {nil, cache} ->
          a = origin + phase["starts_after_s"]
          b = origin + phase["ends_after_s"]

          mode =
            mode_descriptor(path, asset.id, Map.get(phase, "mode_name", config.transition_mode))

          if mode && phase["kind"] != "hold" && b > a && a + step > a && b - step < b &&
               ceil((b - a) / step) + 2 <= min(128, path.policy.max_samples_per_segment) do
            times = Orbital.MissionAnalysis.Support.SampleMesh.epochs(a, b, step, [a, b], :path)

            case probe_times(times, asset, plan, mode, rule, state_at, cache) do
              {nil, _} = next -> {:cont, next}
              result -> {:halt, result}
            end
          else
            {:cont, {nil, cache}}
          end
        end)
      end)
    else
      _ -> {nil, cache}
    end
  end

  def probe(_, _, _, cache), do: {nil, cache}

  defp probe_times(times, asset, plan, mode, rule, state_at, cache) do
    Budget.time_stage("sampled_path_probe", fn ->
      run_probe(times, asset, plan, mode, rule, state_at, cache)
    end)
  end

  defp run_probe(times, asset, plan, mode, rule, state_at, cache) do
    Enum.reduce_while(times, {nil, cache}, fn t, {nil, cache} ->
      Budget.count_stage("sampled_path_probe_samples")
      Budget.count_stage("sampled_path_probe_decisions")

      case state_at.(asset, t) do
        {:ok, state} ->
          phase = Motion.phase_at_epoch(plan, t)
          q = Motion.kinematics_at_phase(phase, plan["source_epoch_s"], t).quaternion
          point = Pointing.new!(state.frame, q)
          key = {Orbital.Foundation.Epoch.to_seconds(state.epoch) * 1.0, point.quaternion, mode}
          {row, cache} = evaluate_rule(asset, {state, point, mode, key}, rule, cache)

          if row["status"] == "violated" do
            witness = %{
              "scope" => "incoming",
              "phase" => phase["kind"],
              "epoch_s" => t,
              "mode" => mode["name"],
              "rule_id" => rule.id,
              "metrics" => row["metrics"]
            }

            {:halt, {witness, cache}}
          else
            {:cont, {nil, cache}}
          end

        _ ->
          {:halt, {nil, cache}}
      end
    end)
  catch
    {:path_evaluation_failed, {:path_rule_error, _, _}, cache} -> {nil, cache}
    {:path_evaluation_failed, :path_evaluation_budget_exhausted, cache} -> {nil, cache}
  end

  def transition(asset, plan, scope, state_at, cache) do
    transition_in_mode(asset, plan, scope, transition_mode(asset, cache), state_at, cache)
  end

  defp transition_mode(asset, cache) do
    if cache.path, do: get_in(cache.path.policy.assets, [asset.id, :transition_mode])
  end

  @doc false
  def transition_identity(asset, plan, scope, cache) do
    transition_identity(asset, plan, scope, transition_mode(asset, cache), cache)
  end

  defp transition_identity(asset, plan, scope, mode, cache) do
    steps = cache.path && cache.path.policy.sample_steps_s

    {:motion, asset.id, scope, mode, plan, steps, cache[:interval_proof_index],
     get_in(cache, [:proposal_bounds, asset.id, :path])}
  end

  def transition_in_mode(asset, plan, scope, mode, state_at, cache) do
    replay_path(
      fn -> transition_identity(asset, plan, scope, mode, cache) end,
      cache,
      fn ->
        transition_uncached(asset, plan, scope, mode, state_at, cache)
      end
    )
  end

  # A final idle certificate belongs only to this independently constructed
  # terminal plan. Never read or populate the proposal replay cache with it.
  def certified_terminal(asset, plan, mode, state_at, cache, proof) do
    result =
      transition_uncached(
        asset,
        plan,
        "terminal_transition_and_hold",
        mode,
        state_at,
        Map.put(cache, :idle_horizon_proof, proof)
      )

    index = tuple_size(result) - 1
    put_elem(result, index, Map.delete(elem(result, index), :idle_horizon_proof))
  end

  defp replay_path(identity, cache, work) do
    if ReplayCache.active?() and cache.path != nil and cache.path.policy.compact_replay do
      key = ReplayCache.digest(identity.())

      case ReplayCache.fetch("path", key) do
        {:ok, prefix} ->
          Tuple.insert_at(prefix, tuple_size(prefix), cache)

        :error ->
          result = work.()

          if elem(result, 0) in [:ok, :infeasible, :unknown],
            do: ReplayCache.store("path", key, Tuple.delete_at(result, tuple_size(result) - 1))

          result
      end
    else
      work.()
    end
  end

  defp transition_uncached(asset, plan, scope, mode, state_at, cache) do
    origin = plan["source_epoch_s"]

    boundaries =
      plan["phases"]
      |> Enum.flat_map(&[origin + &1["starts_after_s"], origin + &1["ends_after_s"]])

    rules = if cache.path, do: Map.get(cache.path.phase_rules, asset.id, []), else: []

    # Batches and moving proofs need the actual phase owner even for
    # policies with no continuous angular rules.
    track_phase = rules != [] or (cache.path != nil and is_map_key(cache, :path_source))

    cache =
      if not track_phase,
        do: cache,
        else:
          Map.put(cache, :phase_checks, %{
            origin: origin,
            state_at: state_at,
            rows: [],
            refutations: [],
            entries: %{},
            failure: nil,
            owner: nil,
            reusable:
              Map.new(rules, fn rule ->
                {rule.id, cache.path.sessions[{asset.id, rule.id}].admission}
              end)
          })

    at = fn t, cache ->
      phase = Motion.phase_at_epoch(plan, t)

      cache =
        if track_phase do
          start = phase["starts_after_s"]
          stop = phase["ends_after_s"]
          owner = if stop > start and t >= origin + start and t <= origin + stop, do: phase
          put_in(cache.phase_checks.owner, owner)
        else
          cache
        end

      {:ok, Motion.kinematics_at_phase(phase, origin, t).quaternion, cache}
    end

    sampled =
      if Enum.any?(plan["phases"], &Map.has_key?(&1, "mode_name")) do
        Enum.reduce_while(
          Enum.filter(plan["phases"], &(&1["ends_after_s"] > &1["starts_after_s"])),
          {:ok, [], cache},
          fn p, {:ok, rows, cache} ->
            a = origin + p["starts_after_s"]
            b = origin + p["ends_after_s"]

            section_mode = Map.get(p, "mode_name", mode)

            case section(asset, p, a, b, scope, section_mode, at, state_at, cache) do
              {:ok, e, cache} -> {:cont, {:ok, rows ++ [e], cache}}
              other -> {:halt, other}
            end
          end
        )
        |> case do
          {:ok, rows, cache} ->
            section_key =
              if plan["hold_placement"], do: "mode_sections", else: "saved_motion_sections"

            {:ok, %{"status" => "supported", section_key => rows}, cache}

          other ->
            other
        end
      else
        result =
          evaluate_path(
            asset,
            origin,
            plan["destination_epoch_s"],
            boundaries,
            scope,
            mode,
            at,
            state_at,
            cache
          )

        # An untagged transition shares one sample grid across phases.
        # Preserve that grid and its witnesses, then check each sweep.
        case result do
          {:ok, evidence,
           %{
             path_source: {^state_at, %{moving_limb: true} = refinement},
             path: %{policy: %{compact_replay: true}}
           } = next} ->
            checked =
              Enum.reduce(plan["phases"], next, fn phase, acc ->
                moving_checks(acc, refinement, asset, phase, "sampled_path_multi")
              end)

            {:ok, evidence, Map.delete(checked, :moving_proofs)}

          _ ->
            result
        end
      end

    if track_phase, do: finish_transition(sampled, asset, plan, rules), else: sampled
  end

  # A right-sided query at the end of a hold belongs to the next phase.
  # Evaluate both endpoints in this section's mode even with a continuous
  # interior proof. Neighbouring sections check their own modes separately.
  defp section(asset, phase, a, b, scope, mode, at, state_at, cache) do
    # Compile a stationary section once. Both boundary queries still resolve
    # the owner on the plan clock, including collapsed and saved phases.
    at =
      if phase["kind"] == "hold" and is_nil(phase["source_phase"]) and
           phase["angular_velocity_inertial_deg_s"] == [0, 0, 0] and
           phase["angular_acceleration_inertial_deg_s2"] == [0, 0, 0] do
        q = Motion.phase_at(phase, 0.0).quaternion

        fn
          t, %{phase_checks: %{owner: ^phase}} = c when t > a and t < b -> {:ok, q, c}
          t, c when t > a and t < b and not is_map_key(c, :phase_checks) -> {:ok, q, c}
          t, c -> at.(t, c)
        end
      else
        fn
          t, %{phase_checks: %{owner: ^phase, origin: origin}} = c when t > a and t < b ->
            {:ok, Motion.kinematics_at_phase(phase, origin, t).quaternion, c}

          t, c ->
            at.(t, c)
        end
      end

    result =
      check_section(
        asset,
        phase,
        a,
        b,
        scope,
        mode,
        at,
        state_at,
        Map.put(cache, :path_section, phase)
      )

    index = tuple_size(result) - 1
    put_elem(result, index, Map.drop(elem(result, index), [:path_section, :moving_proofs]))
  end

  defp check_section(asset, phase, a, b, scope, mode, at, state_at, cache) do
    policy = cache.path && cache.path.policy
    proof = get_in(cache, [:proposal_bounds, asset.id, :path])

    if is_map(proof) and proof["method"] == "fixed_inertial_enclosure" and proof["mode"] == mode and
         a >= proof["starts_at_s"] and b <= proof["ends_at_s"] and b > a and
         phase["kind"] == "hold" and is_nil(phase["source_phase"]) and
         phase["angular_velocity_inertial_deg_s"] == [0, 0, 0] and
         phase["angular_acceleration_inertial_deg_s2"] == [0, 0, 0] and
         Orbital.Foundation.Quaternion.distance_deg(
           phase["quaternion_wxyz"],
           proof["quaternion_wxyz"]
         ) < 1.0e-9 and
         Enum.all?(policy.sample_steps_s, fn step ->
           ceil((b - a) / step) + 2 <= policy.max_samples_per_segment and a + step > a and
             b - step < b
         end) do
      with {:ok, _, cache} <- evaluate_path(asset, a, a, [a], scope, mode, at, state_at, cache),
           {:ok, _, cache} <- evaluate_path(asset, b, b, [b], scope, mode, at, state_at, cache) do
        Orbital.MissionAnalysis.Budget.count_stage("certified_standby_dwells")

        {:ok,
         %{
           "status" => "supported",
           "scope" => scope,
           "mode" => mode,
           "starts_at_s" => a,
           "ends_at_s" => b,
           "method" => "standby_certificate",
           "tested_endpoints" => [a, b]
         }, cache}
      end
    else
      evaluate_path(asset, a, b, [a, b], scope, mode, at, state_at, cache)
    end
  end

  defp finish_transition({:error, reason, cache}, _, _, _),
    do: {:error, reason, Map.delete(cache, :phase_checks)}

  defp finish_transition({:ok, evidence, cache}, asset, plan, rules) do
    cache =
      Enum.reduce(plan["phases"], cache, fn phase, cache ->
        if phase["ends_after_s"] > phase["starts_after_s"] do
          Enum.reduce(rules, cache, fn rule, cache ->
            elem(assess_phase(asset, phase, rule, cache), 1)
          end)
        else
          cache
        end
      end)

    if cache.phase_checks.failure,
      do: throw({:path_evaluation_failed, elem(cache.phase_checks.failure, 1), cache})

    refutations = cache.phase_checks.refutations
    {rows, cache} = take_phase_rows(cache)
    rows = if refutations == [], do: rows, else: rows ++ Enum.reverse(refutations)
    evidence = attach_phase_rows(evidence, rows)

    if Enum.any?(rows, &(&1["status"] == "violated")),
      do:
        {:infeasible, :path_constraint_violated, Map.put(evidence, "status", "violated"), cache},
      else: {:ok, evidence, cache}
  catch
    {:path_evaluation_failed, reason, cache} -> {:error, reason, Map.delete(cache, :phase_checks)}
  end

  defp finish_transition({status, reason, evidence, cache}, _, _, _) do
    {rows, cache} = take_phase_rows(cache)
    {status, reason, attach_phase_rows(evidence, rows), cache}
  end

  defp take_phase_rows(cache) do
    {checks, cache} = Map.pop!(cache, :phase_checks)
    {Enum.reverse(checks.rows), cache}
  end

  defp attach_phase_rows(evidence, []), do: evidence

  defp attach_phase_rows(%{"idle_horizon_certificate" => _} = evidence, rows),
    do: Map.put(evidence, "angular_phase_checks", rows)

  defp attach_phase_rows(evidence, rows) do
    Map.merge(evidence, %{
      "angular_phase_checks" => rows,
      "limits" =>
        "Phase proof indices identify continuous coverage. Other rule rows retain their requested sample evidence."
    })
  end

  defp assess_phase(asset, phase, rule, cache) do
    checks = cache.phase_checks
    key = {phase, rule.id}

    case checks.entries do
      %{^key => marker} ->
        {marker, cache}

      _ ->
        {result, cache} = phase_result(asset, checks.origin, phase, rule, checks.state_at, cache)

        {coverage, status, bounds} =
          case result do
            {:continuous, status, bounds} -> {"continuous_fixed_axis_phase", status, bounds}
            {:continuous, status} -> {"continuous_fixed_axis_phase", status, nil}
            :sampled -> {"inconclusive", "unknown", nil}
            {:error, _} -> {"inconclusive", "unknown", nil}
          end

        row = %{
          "phase" => phase["kind"],
          "starts_after_s" => phase["starts_after_s"],
          "ends_after_s" => phase["ends_after_s"],
          "rule_id" => rule.id,
          "coverage" => coverage,
          "status" => status
        }

        row = if bounds, do: Map.put(row, "bounds", bounds), else: row

        marker =
          if bounds && status == "supported",
            do: %{
              "rule_id" => rule.id,
              "status" => status,
              "phase_proof_index" => map_size(checks.entries)
            }

        failure =
          if match?({:error, _}, result), do: checks.failure || result, else: checks.failure

        checks = %{
          checks
          | failure: failure,
            rows: [row | checks.rows],
            entries: Map.put(checks.entries, key, marker)
        }

        {marker, %{cache | phase_checks: checks}}
    end
  end

  defp phase_result(asset, origin, phase, rule, state_at, cache) do
    runtime = cache.path
    key = {:phase, rule.id, origin, phase}

    case cached(runtime, asset.id, key) do
      {:ok, result} ->
        {result, cache}

      :error ->
        if runtime.evaluations >= runtime.policy.max_evaluations,
          do: throw({:path_evaluation_failed, :path_evaluation_budget_exhausted, cache})

        Orbital.MissionAnalysis.Budget.charge!("path")
        captured = runtime.sessions[{asset.id, rule.id}]

        case captured.module.phase_check(captured.session, phase, origin, &state_at.(asset, &1)) do
          {:error, _} = error ->
            # Preserve sampled domain errors and first-issue witnesses. A midpoint
            # failure still aborts a transition if its requested samples all pass.
            {error, %{cache | path: %{runtime | evaluations: runtime.evaluations + 1}}}

          result ->
            runtime = %{
              runtime
              | insertions: runtime.insertions + 1,
                values: put_cached(runtime, asset.id, key, result),
                evaluations: runtime.evaluations + 1
            }

            {result, %{cache | path: runtime}}
        end
    end
  end

  defp evaluate_path(
         _asset,
         _start,
         _stop,
         _boundaries,
         _scope,
         _mode,
         _at,
         _state_at,
         %{path: nil} = cache
       ),
       do: {:ok, %{"status" => "not_enabled"}, cache}

  defp evaluate_path(asset, start, stop, boundaries, scope, mode, at, state_at, cache) do
    runtime = cache.path

    cond do
      not Map.has_key?(runtime.policy.assets, asset.id) ->
        {:unknown, :path_configuration_missing,
         %{"status" => "unknown", "reason" => "path_configuration_missing", "scope" => scope},
         cache}

      mode_descriptor(runtime, asset.id, mode) == nil ->
        {:unknown, :payload_mode_not_declared,
         %{"status" => "unknown", "reason" => "payload_mode_not_declared", "scope" => scope},
         cache}

      start < Orbital.Foundation.Epoch.to_seconds(hd(asset.trajectory.states).epoch) or
          stop > Orbital.Foundation.Epoch.to_seconds(List.last(asset.trajectory.states).epoch) ->
        {:unknown, :path_outside_coverage,
         %{
           "status" => "unknown",
           "reason" => "path_outside_trajectory_coverage",
           "scope" => scope
         }, cache}

      true ->
        {levels, cache} =
          Enum.map_reduce(runtime.policy.sample_steps_s, cache, fn step, cache ->
            level(
              asset,
              start,
              stop,
              boundaries,
              scope,
              mode_descriptor(runtime, asset.id, mode),
              step,
              at,
              state_at,
              cache
            )
          end)

        statuses = Enum.map(levels, & &1["status"])

        status =
          cond do
            "violated" in statuses -> "violated"
            "unknown" in statuses -> "unknown"
            true -> "supported"
          end

        evidence = %{
          "status" => status,
          "scope" => scope,
          "mode" => mode,
          "starts_at_s" => start,
          "ends_at_s" => stop,
          "resolution_status" =>
            if(length(Enum.uniq(statuses)) == 1,
              do: "agrees_across_tested_steps",
              else: "changes_across_tested_steps"
            ),
          "levels" => levels,
          "limits" =>
            "sampled path checks only; no continuous or mode-switch-mechanism certification"
        }

        evidence =
          if proof = cache[:idle_horizon_proof] do
            Map.merge(evidence, %{
              "idle_horizon_certificate" => proof,
              "limits" =>
                "The enclosure covers the stationary suffix. Each level reports sampled and skipped ticks up to its stopping point."
            })
          else
            evidence
          end

        case status do
          "supported" -> {:ok, evidence, cache}
          "violated" -> {:infeasible, :path_constraint_violated, evidence, cache}
          "unknown" -> {:unknown, :path_constraint_unknown, evidence, cache}
        end
    end
  catch
    {:path_evaluation_failed, reason, failed_cache} ->
      {:error, reason, Map.drop(failed_cache, [:path_stage, :prepaid])}
  end

  defp level(asset, start, stop, boundaries, scope, mode, step, at, state_at, cache) do
    kind =
      case cache[:path_section] do
        %{"kind" => "hold"} when stop - start > 10 -> "long_hold"
        %{"kind" => "hold"} -> "short_hold"
        nil when scope == "activity" -> "activity"
        nil -> "multi"
        _ -> "moving"
      end

    caller = if scope == "terminal_transition_and_hold", do: "horizon", else: "verification"
    stage = "sampled_path_" <> caller <> "_" <> kind

    before = cache.path.evaluations

    {row, next} =
      Budget.time_stage(stage, fn ->
        sample_level(
          asset,
          start,
          stop,
          boundaries,
          scope,
          mode,
          step,
          at,
          state_at,
          prepare_moving(cache, asset, state_at, stage)
        )
      end)

    Budget.count_stage(stage <> "_charged", next.path.evaluations - before)
    n = row["tested_sample_count"]
    Budget.count_stage(stage <> "_samples", n)

    Budget.count_stage(
      stage <> "_decisions",
      n * length(cache.path.policy.assets[asset.id].rules)
    )

    {row, Map.delete(next, :path_stage)}
  end

  defp prepare_moving(cache, asset, state_at, stage) do
    cache = Map.put(cache, :path_stage, stage)

    case cache do
      %{
        path_source: {^state_at, %{moving_limb: true} = refinement},
        path_section: %{"kind" => kind} = phase,
        path: %{policy: %{compact_replay: true}},
        phase_checks: _
      }
      when kind != "hold" and not is_map_key(cache, :moving_proofs) ->
        moving_checks(cache, refinement, asset, phase, stage)

      _ ->
        cache
    end
  end

  defp moving_checks(cache, refinement, asset, phase, stage) do
    origin = cache.phase_checks.origin
    a = origin + phase["starts_after_s"]
    b = origin + phase["ends_after_s"]
    finest = Enum.min(cache.path.policy.sample_steps_s)
    rules = cache.path.policy.assets[asset.id].rules

    {proofs, rows} =
      for rule <- rules,
          %{module: Angular, session: %{kind: kind} = s} <- [
            cache.path.sessions[{asset.id, rule.id}]
          ],
          kind in ["body_limb", "moon_limb"],
          b > a and is_nil(phase["source_phase"]),
          phase["angular_velocity_inertial_deg_s"] != [0, 0, 0] or
            phase["angular_acceleration_inertial_deg_s2"] != [0, 0, 0],
          Orbital.Astro.Environment.Provider.covers_span?(s.scene, a, b),
          cells = Orbital.MissionAnalysis.Screening.position_cells(refinement, asset, s.scene),
          is_binary(cells),
          reduce: {%{}, cache.phase_checks.refutations} do
        {proofs, rows} ->
          {ranges, decision} = Clearance.sweep(cells, phase, origin, s, finest)
          # Even a short cell can prove an inter-sample violation. Retain
          # the original replay grid for spans shorter than one fine step.
          ranges = Enum.filter(ranges, fn {lo, hi} -> hi - lo >= finest end)

          if cache[:path_section],
            do: Budget.count_stage(stage <> "_certificates", length(ranges))

          proofs = if ranges == [], do: proofs, else: Map.put(proofs, rule.id, {a, b, ranges})

          # The compact replay keeps successful spans transient. Only an
          # otherwise passing path needs a continuous violation as evidence.
          case decision do
            {:violated, bounds} ->
              Budget.count_stage(stage <> "_refuted")

              row = %{
                "phase" => phase["kind"],
                "starts_after_s" => phase["starts_after_s"],
                "ends_after_s" => phase["ends_after_s"],
                "rule_id" => rule.id,
                "coverage" => "continuous_fixed_axis_phase",
                "status" => "violated",
                "bounds" => bounds
              }

              {proofs, [row | rows]}

            :supported ->
              Budget.count_stage(stage <> "_fully_certified")
              {proofs, rows}

            :sampled ->
              {proofs, rows}
          end
      end

    cache |> put_in([:phase_checks, :refutations], rows) |> Map.put(:moving_proofs, proofs)
  end

  defp sample_level(
         asset,
         start,
         stop,
         boundaries,
         scope,
         mode,
         step,
         at,
         state_at,
         cache
       ) do
    maximum = cache.path.policy.max_samples_per_segment
    count = trunc(:math.floor(max(0.0, stop - start) / step))

    cond do
      count + 1 > maximum ->
        {%{
           "sample_step_s" => step,
           "status" => "unknown",
           "reason" => "path_sample_budget_exhausted",
           "tested_sample_count" => 0
         }, cache}

      stop > start and (start + step == start or stop - step == stop) ->
        {%{
           "sample_step_s" => step,
           "status" => "unknown",
           "reason" => "path_epoch_precision_exhausted",
           "tested_sample_count" => 0
         }, cache}

      true ->
        compact = cache.path.policy.compact_replay

        {times, skipped} =
          cond do
            cache[:idle_horizon_proof] != nil ->
              Orbital.MissionAnalysis.Support.SampleMesh.certified_suffix(
                start,
                stop,
                step,
                boundaries,
                cache.idle_horizon_proof["starts_at_s"]
              )

            compact ->
              {Orbital.MissionAnalysis.Support.SampleMesh.epochs(
                 start,
                 stop,
                 step,
                 boundaries,
                 :path
               ), 0}

            true ->
              {(Enum.map(0..count, &(start + &1 * step)) ++ boundaries ++ [stop])
               |> Enum.filter(&(&1 >= start and &1 <= stop))
               |> Enum.map(&(&1 * 1.0))
               |> Enum.uniq()
               |> Enum.sort(), 0}
          end

        # A section has only its two endpoints and the uniform interior.
        # Keep the original mesh for general boundaries and precision limits.
        section? =
          compact and skipped == 0 and boundaries == [start, stop] and
            Batch.regular?(start, stop, step)

        interior = if section?, do: ceil((stop - start) / step) - 1
        total = if section?, do: interior + 2, else: Enum.count(times)

        if total + skipped > maximum do
          {%{
             "sample_step_s" => step,
             "status" => "unknown",
             "reason" => "path_sample_budget_exhausted",
             "tested_sample_count" => 0
           }, cache}
        else
          visit = fn t, {samples, prior, tested, largest, cache} ->
            {:ok, sample, cache} = visit_sample(asset, t, scope, mode, at, state_at, cache, prior)
            cache = Map.delete(cache, :prepaid)
            largest = if prior, do: max(largest, t - prior["epoch_s"]), else: largest
            samples = if compact, do: [], else: [sample | samples]
            next = {samples, sample, tested + 1, largest, cache}
            if sample["status"] == "supported", do: {:cont, next}, else: {:halt, next}
          end

          initial = {[], nil, 0, 0.0, cache}

          {samples, last, tested, largest, cache} =
            if section? do
              batch = &Batch.interior(&1, asset, mode, state_at, start, stop, step, interior)
              reduce_section(start, stop, step, interior, initial, visit, batch)
            else
              Enum.reduce_while(times, initial, visit)
            end

          samples = Enum.reverse(samples)
          status = last["status"]

          row = %{
            "sample_step_s" => step,
            "status" => status,
            "tested_sample_count" => tested,
            "largest_tested_interval_s" => largest,
            "coverage" =>
              if(status == "supported",
                do: "all_requested_path_samples",
                else: "prefix_stopped_at_first_unsupported_sample"
              ),
            "first_issue" => if(status == "supported", do: :null, else: last),
            "samples" => samples
          }

          if skipped > 0 and last["epoch_s"] == stop do
            Budget.count_stage("idle_horizon_skipped", skipped)

            {Map.merge(row, %{
               "certified_skip_count" => skipped,
               "coverage" =>
                 if(status == "supported",
                   do: "sampled_and_certified",
                   else: "sampled_and_certified_to_first_issue"
                 )
             }), cache}
          else
            {row, cache}
          end
        end
    end
  end

  # Sampling the left endpoint establishes phase ownership and evaluates
  # any continuous proofs. The right endpoint may belong to the next phase.
  defp reduce_section(start, stop, step, interior, initial, visit, batch) do
    case visit.(start, initial) do
      {:halt, result} ->
        result

      {:cont, {_, first, _, _, cache} = acc} ->
        resume = fn index, acc ->
          Enum.reduce_while(index..(interior + 1), acc, fn i, acc ->
            visit.(if(i > interior, do: stop, else: start + i * step), acc)
          end)
        end

        case batch.(cache) do
          :scalar ->
            resume.(1, acc)

          {:ok, next} ->
            prior = %{first | "epoch_s" => start + interior * step}
            elem(visit.(stop, {[], prior, interior + 1, step, next}), 1)

          {:resume, index, next} ->
            prior = %{first | "epoch_s" => start + (index - 1) * step}
            # The scalar visitor owns adjudication and proof substitution.
            # If it clears the flagged tick, continue through the right endpoint.
            resume.(index, {[], prior, index, step, next})
        end
    end
  end

  defp visit_sample(asset, t, scope, mode, at, state_at, cache, prior) do
    with {:ok, q, cache} <- at.(t, cache), {:ok, state} <- state_at.(asset, t) do
      point = Pointing.new!(state.frame, q)

      # A supported continuous proof is invariant inside its owning section.
      # Recheck admission at every epoch, retaining the exact proof witnesses.
      if reusable_sample?(cache, prior, state, point, t) do
        {:ok, %{prior | "epoch_s" => t}, cache}
      else
        check_sample(asset, t, scope, mode, state, point, cache)
      end
    else
      {:unknown, reason, cache} ->
        {:ok,
         %{
           "epoch_s" => t,
           "scope" => scope,
           "mode" => mode,
           "status" => "unknown",
           "reason" => inspect(reason),
           "rules" => []
         }, cache}

      {:error, reason, cache} ->
        throw({:path_evaluation_failed, reason, cache})

      {:error, reason} ->
        throw({:path_evaluation_failed, reason, cache})
    end
  end

  defp reusable_sample?(
         %{
           path_section: phase,
           phase_checks: %{owner: phase, reusable: admissions, origin: origin}
         },
         %{"rules" => rows, "epoch_s" => previous},
         state,
         point,
         t
       )
       when is_map(phase) do
    previous >= origin + phase["starts_after_s"] and t < origin + phase["ends_after_s"] and
      Orbital.Foundation.Epoch.to_seconds(state.epoch) == t and
      Enum.all?(rows, fn
        %{"phase_proof_index" => _, "rule_id" => id, "status" => "supported"} = marker
        when map_size(marker) == 3 ->
          admissions[id].(state, point) == :ok

        _ ->
          false
      end)
  end

  defp reusable_sample?(_, _, _, _, _), do: false

  defp check_sample(asset, t, scope, mode, state, point, cache) do
    # All rule keys in this asset partition share the same sample term.
    key = {Orbital.Foundation.Epoch.to_seconds(state.epoch) * 1.0, point.quaternion, mode}

    sample = {state, point, mode, key}

    {rules, cache} =
      Enum.map_reduce(cache.path.policy.assets[asset.id].rules, cache, fn rule, cache ->
        transition_sample_rule(asset, sample, rule, t, cache)
      end)

    statuses = Enum.map(rules, & &1["status"])

    status =
      cond do
        "violated" in statuses -> "violated"
        "unknown" in statuses -> "unknown"
        true -> "supported"
      end

    {rules, cache} =
      if status != "supported" and
           (Map.has_key?(cache, :interval_proof_index) or
              Map.has_key?(cache, :phase_checks)) do
        Enum.zip(rules, cache.path.policy.assets[asset.id].rules)
        |> Enum.map_reduce(cache, fn {row, rule}, c ->
          if Map.has_key?(row, "phase_proof_index") or
               Enum.any?(Map.get(cache, :proof_fields, []), &Map.has_key?(row, &1)) or
               Map.has_key?(row, "moving_proof"),
             do: evaluate_rule(asset, sample, rule, c),
             else: {row, c}
        end)
      else
        if is_map_key(cache, :moving_proofs) do
          for %{"moving_proof" => true} <- rules,
              do: Budget.count_stage(cache.path_stage <> "_certified_skips")
        end

        {rules, cache}
      end

    {:ok,
     %{
       "epoch_s" => t,
       "scope" => scope,
       "mode" => mode,
       "status" => status,
       "rules" => rules
     }, cache}
  end

  defp transition_sample_rule(
         asset,
         {state, _, _, _} = sample,
         %{id: id} = rule,
         t,
         %{moving_proofs: proofs, path_section: phase, phase_checks: %{owner: phase}} = cache
       )
       when is_map_key(proofs, id) do
    {a, b, ranges} = proofs[id]

    scene = cache.path.sessions[{asset.id, id}].session.scene

    if Orbital.Foundation.Epoch.to_seconds(state.epoch) == t and t > a and t < b and
         Enum.any?(ranges, fn {lo, hi} -> t >= lo and t <= hi end) and
         Orbital.Astro.SphericalScene.validate_state(scene, state) == :ok do
      {%{"status" => "supported", "moving_proof" => true}, cache}
    else
      sample_rule(asset, sample, rule, cache)
    end
  end

  defp transition_sample_rule(
         asset,
         {state, point, _, _} = sample,
         %{id: id} = rule,
         t,
         %{phase_checks: %{reusable: reusable, owner: phase}} = cache
       )
       when is_function(:erlang.map_get(id, reusable), 2) and is_map(phase) do
    if Orbital.Foundation.Epoch.to_seconds(state.epoch) != t do
      sample_rule(asset, sample, rule, cache)
    else
      {marker, cache} = assess_phase(asset, phase, rule, cache)

      case marker && reusable[id].(state, point) do
        :ok ->
          {marker, cache}

        {:error, reason} ->
          throw({:path_evaluation_failed, {:path_rule_error, id, reason}, cache})

        _ ->
          sample_rule(asset, sample, rule, cache)
      end
    end
  end

  defp transition_sample_rule(asset, sample, rule, _t, cache),
    do: sample_rule(asset, sample, rule, cache)

  defp sample_rule(
         asset,
         {state, point, mode, _} = sample,
         rule,
         %{interval_proof_index: index} = cache
       )
       when is_map_key(index, rule.id) do
    if Check.interval_proof_applies?(rule.module, mode) do
      scene = cache.path.sessions[{asset.id, rule.id}].session.scene

      case IntervalIndex.result(index, rule.id, state, point, scene) do
        nil ->
          evaluate_rule(asset, sample, rule, cache)

        result ->
          Budget.count_stage((cache[:path_stage] || "sampled_path_probe") <> "_interval")
          {result, cache}
      end
    else
      evaluate_rule(asset, sample, rule, cache)
    end
  end

  defp sample_rule(asset, sample, rule, cache),
    do: evaluate_rule(asset, sample, rule, cache)

  defp evaluate_rule(asset, {state, point, mode, sample_key}, rule, cache) do
    runtime = cache.path
    key = {rule.id, sample_key}

    case cached(runtime, asset.id, key) do
      {:ok, result} ->
        cached_sample(result, cache)

      :error ->
        captured = runtime.sessions[{asset.id, rule.id}]
        sun_key = shared_key(runtime.shared_sun, captured, rule.id, state, point)

        case sun_key && Map.get(runtime.shared_sun, sun_key) do
          nil -> invoke_rule(asset, state, point, mode, rule, cache, captured, key, sun_key)
          result -> cached_sample(result, cache)
        end
    end
  end

  defp cached_sample(result, cache) do
    Budget.count_stage((cache[:path_stage] || "sampled_path_probe") <> "_cache_hits")
    {result, cache}
  end

  # A check may declare that its result depends only on a key it can compute
  # from the spacecraft state and orientation (see `Check.shared_result_key/4`).
  defp shared_key(nil, _, _, _, _), do: nil

  defp shared_key(_, captured, id, state, point),
    do: Check.shared_result_key(captured.module, captured.session, id, state, point)

  defp invoke_rule(asset, state, point, mode, rule, cache, captured, key, sun_key) do
    runtime = cache.path

    sample_time = Orbital.Foundation.Epoch.to_seconds(state.epoch)

    {cache, charge} =
      case cache[:prepaid] do
        {epoch, ids} when epoch == sample_time ->
          if rule.id in ids,
            do: {%{cache | prepaid: {epoch, List.delete(ids, rule.id)}}, 0},
            else: {cache, 1}

        _ ->
          {cache, 1}
      end

    if charge == 1 do
      if runtime.evaluations >= runtime.policy.max_evaluations,
        do: throw({:path_evaluation_failed, :path_evaluation_budget_exhausted, cache})

      Budget.charge!("path")
    end

    case captured.module.evaluate(state, point, mode, captured.session) do
      {:ok, %Result{} = r} ->
        runtime =
          if captured.validate_result do
            captured.validate_result.(r)
            runtime
          else
            validator = Result.validator_for!(r)
            put_in(runtime.sessions[{asset.id, rule.id}].validate_result, validator)
          end

        result = %{
          "rule_id" => rule.id,
          "status" => Result.status(r),
          "checks" => r.checks,
          "metrics" => Orbital.MissionAnalysis.ReportData.pending(r.metrics, "path metrics")
        }

        # Shared final-horizon Sun rows are already closed evidence. Project
        # them once so each asset's report can retain the same checks and metrics.
        {result, shared_sun} =
          if sun_key && map_size(runtime.shared_sun) < @max_shared_sun_results do
            row = Orbital.MissionAnalysis.ReportData.encode(result)
            {row, Map.put(runtime.shared_sun, sun_key, row)}
          else
            {result, runtime.shared_sun}
          end

        runtime = %{
          runtime
          | insertions: runtime.insertions + 1,
            values: put_cached(runtime, asset.id, key, result),
            shared_sun: shared_sun,
            evaluations: runtime.evaluations + charge
        }

        {result, %{cache | path: runtime}}

      {:error, reason} ->
        throw({:path_evaluation_failed, {:path_rule_error, rule.id, reason}, cache})

      _ ->
        throw({:path_evaluation_failed, {:invalid_path_rule_result, rule.id}, cache})
    end
  end

  def begin_horizon(%{path: %{policy: %{reuse_sun_checks: true}}} = cache),
    do: put_in(cache, [:path, :shared_sun], %{})

  def begin_horizon(cache), do: cache

  def brief(%{"levels" => levels} = e),
    do: %{e | "levels" => Enum.map(levels, &Map.delete(&1, "samples"))}

  def brief(%{"mode_sections" => sections} = evidence),
    do: %{evidence | "mode_sections" => Enum.map(sections, &brief/1)}

  def brief(e), do: e

  def brief_details(details),
    do:
      Map.update(details, "path_checks", %{}, fn checks ->
        Map.new(checks, fn {k, v} -> {k, brief(v)} end)
      end)

  # Final horizon checking owns the last path queries for each asset. Drop its
  # whole partition only after those queries complete; counters and evidence
  # survive. Reopening a released partition would silently spend extra budget.
  def release_asset(%{path: nil} = cache, _id), do: cache

  def release_asset(cache, id) do
    runtime = cache.path

    %{
      cache
      | path: %{
          runtime
          | values: Map.delete(runtime.values, id),
            released_assets: MapSet.put(runtime.released_assets, id)
        }
    }
  end

  def release(%{path: nil} = cache), do: cache

  def release(cache) do
    runtime = cache.path

    %{
      cache
      | path: %{
          runtime
          | values: %{},
            shared_sun: nil,
            released_assets:
              MapSet.union(runtime.released_assets, MapSet.new(Map.keys(runtime.policy.assets)))
        }
    }
  end

  defp cached(runtime, id, key) do
    if MapSet.member?(runtime.released_assets, id),
      do: raise(ArgumentError, "path cache for asset #{id} has been released")

    Map.fetch(Map.get(runtime.values, id, %{}), key)
  end

  defp put_cached(runtime, id, key, result) do
    # Reservations do not consume cache capacity. Only inserted decisions rotate it.
    limit = runtime.policy.max_cached_results

    if limit && runtime.insertions > 0 && rem(runtime.insertions, limit) == 0,
      do: Budget.count_stage("sampled_path_scalar_rotations")

    values = if limit && rem(runtime.insertions, limit) == 0, do: %{}, else: runtime.values
    partition = Map.get(values, id, %{})
    Map.put(values, id, Map.put(partition, key, result))
  end

  def describe(nil), do: :null

  def describe(runtime),
    do: %{
      "rule_evaluation_count" => runtime.evaluations,
      "policy" => Policy.describe(runtime.policy),
      "captured_rules" =>
        runtime.sessions
        |> Enum.sort_by(fn {{a, r}, _} -> {a, r} end)
        |> Enum.map(fn {{a, r}, s} ->
          %{"asset_id" => a, "rule_id" => r, "assumptions" => s.assumptions}
        end),
      "coverage" =>
        "segment evidence only; see horizon_coverage for full-horizon status, otherwise initial through last activity only"
    }
end
