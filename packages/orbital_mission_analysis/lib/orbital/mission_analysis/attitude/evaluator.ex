defmodule Orbital.MissionAnalysis.Attitude.Evaluator do
  @moduledoc """
  Decodes an ordered opportunity proposal using bounded placement and shared
  attitude, path, horizon and resource checks. It does not choose priority order.
  Every call starts from the declared initial state and replays the full fleet.
  """
  alias Orbital.MissionAnalysis.Attitude.Evaluator.Checks
  alias Orbital.MissionAnalysis.Resource.Runner, as: ResourceRunner
  alias Orbital.Foundation.Frame
  alias Orbital.MissionAnalysis.Scheduling.Commitments
  alias Orbital.MissionAnalysis.Path.Runner, as: PathRunner
  alias Orbital.MissionAnalysis.Attitude.{Tracking, Horizon, Timeline}
  alias Orbital.MissionAnalysis.OpportunityPartitions.Frontier
  alias Orbital.MissionAnalysis.DiscoveryBatch
  alias Orbital.Attitude.Motion
  alias Orbital.MissionAnalysis.Support.ReplayCache
  alias Orbital.MissionAnalysis.{Budget, Screening}

  def prepare(assets, requests, sessions, policy, context) do
    assets = Map.new(assets, &{&1.id, &1})
    requests = Map.new(requests, &{&1.id, &1})
    validate_frames!(assets, policy)
    Horizon.validate!(assets, policy)

    if policy.path_constraints do
      for {id, path} <- policy.path_constraints.assets,
          rule <- path.rules,
          Code.ensure_loaded?(rule.module),
          function_exported?(rule.module, :validate_mount!, 2) do
        rule.module.validate_mount!(rule.configuration, policy.assets[id].pointing_configurations)
      end
    end

    if policy.resources do
      for {id, models} <- policy.resources.assets do
        wheels =
          Enum.filter(
            models,
            &(&1.module == Orbital.MissionAnalysis.Resource.ReactionWheels)
          )

        unless length(wheels) <= 1,
          do: raise(ArgumentError, "only one wheel array per asset supported")

        for m <- wheels do
          rigid = policy.assets[id][:rigid_body]

          if rigid &&
               rigid.inertia_tensor_kg_m2 !=
                 Orbital.Attitude.Motion.Inertia.new!(m.configuration["inertia_tensor_kg_m2"]),
             do: raise(ArgumentError, "wheel and rigid-body inertia tensors must match")
        end
      end
    end

    cache = %{
      values: %{},
      evaluations: 0,
      resource:
        ResourceRunner.prepare(
          policy.resources,
          assets,
          requests,
          sessions,
          context,
          policy.path_constraints
        ),
      path: PathRunner.prepare(policy.path_constraints, assets, Map.values(requests), context)
    }

    {:ok,
     %{
       assets: assets,
       requests: requests,
       sessions: sessions,
       policy: policy,
       initial_cache: cache
     }}
  catch
    {:resource_preparation_failed, asset, model, reason} ->
      {:error, {:resource_preparation_failed, asset, model, reason}}

    {:path_preparation_failed, asset, rule, reason} ->
      {:error, {:path_preparation_failed, asset, rule, reason}}
  end

  def evaluate(
        runtime,
        opportunities,
        refinement,
        separation,
        state_at,
        protected \\ [],
        shared? \\ false
      ) do
    evaluate_candidates(
      runtime,
      opportunities,
      refinement,
      separation,
      state_at,
      protected,
      shared?
    )
  catch
    {:resource_preparation_failed, asset, model, reason} ->
      {:error, {:resource_preparation_failed, asset, model, reason}}

    {:path_preparation_failed, asset, rule, reason} ->
      {:error, {:path_preparation_failed, asset, rule, reason}}
  end

  # Each phase tail-calls the next without retaining previous cache versions.
  defp evaluate_candidates(
         runtime,
         opportunities,
         refinement,
         separation,
         state_at,
         protected,
         shared?
       ) do
    %{
      assets: assets,
      requests: requests,
      sessions: sessions,
      policy: policy,
      initial_cache: cache
    } = runtime

    for {id, config} <- policy.assets, request_id = config[:continuation_request_id] do
      request = requests[request_id]

      unless (request && request.segment && request.segment.asset_id == id) and
               config.initial != :unknown and
               request.starts_at_s == Orbital.Foundation.Epoch.to_seconds(config.initial.epoch) and
               request.segment.starts_at_s < request.starts_at_s and
               Enum.any?(
                 protected,
                 &(&1["asset_id"] == id and &1["request_id"] == request_id and
                     &1["starts_at_s"] == request.starts_at_s and
                     &1["ends_at_s"] == request.ends_at_s)
               ),
             do:
               raise(
                 ArgumentError,
                 "running activity requires its original-asset reservation at the current boundary"
               )
    end

    for {asset, config} <- policy.assets,
        {id, record} <- get_in(config, [:saved_motion, "acquisitions"]) || %{},
        record["strict"] do
      request = requests[id]

      unless request &&
               Enum.any?(
                 protected,
                 &(&1["asset_id"] == asset and &1["request_id"] == id and
                     &1["starts_at_s"] == record["ends_at_s"] and
                     &1["ends_at_s"] == record["ends_at_s"] + request.duration_s)
               ),
             do:
               raise(
                 ArgumentError,
                 "committed acquisition requires its exact destination activity"
               )
    end

    cache =
      if refinement &&
           (Map.get(refinement, :path_state) || Map.get(refinement, :interval_checks, []) != []),
         do: Map.put(cache, :limb_refinement, refinement),
         else: cache

    balances = Map.new(assets, fn {id, a} -> {id, a.resource_budgets} end)

    with {:ok, seeded, decisions, cache} <-
           seed_protected(runtime, protected, refinement, separation, state_at, cache) do
      balances = Commitments.reserve!(balances, seeded)

      initial = {:ok, Enum.reverse(seeded), Enum.reverse(decisions), balances, cache}

      case opportunities do
        {:feedback, %{frontier: {:writer, _, _, _}} = store, scene, _} ->
          join_proposals(store, scene, state_at, initial)

        _ ->
          reduce_candidates(
            opportunities,
            requests,
            separation,
            initial,
            sessions,
            fn opportunity, sessions, state ->
              candidate(
                opportunity,
                sessions,
                state,
                assets[opportunity["asset_id"]],
                requests,
                policy,
                refinement,
                separation,
                state_at,
                shared?
              )
            end
          )
      end
      |> case do
        {:ok, activities, decisions, balances, cache} ->
          activities = Enum.sort_by(activities, &{&1["starts_at_s"], &1["id"]})

          measure_site_labels(cache)

          finish_paths(
            assets,
            policy,
            state_at,
            %{activities: activities, decisions: decisions, balances: balances},
            Map.drop(cache, [:site_search, :site_prefixes])
          )
          |> with_site_stats(cache[:site_search])

        error ->
          error
      end
    end
  end

  # Measure the final per-asset tables before dropping them for independent
  # replay. Flat serialization would count each shared motion plan many times.
  defp measure_site_labels(%{site_prefixes: prefixes} = cache) do
    if Budget.timing?() do
      for {id, prefix} <- prefixes do
        labels = {prefix, get_in(cache, [:phase_transfers, id])}
        bytes = :erts_debug.size_shared(labels) * :erlang.system_info(:wordsize)
        Budget.count_stage("site_label_bytes", bytes)
        Budget.peak_stage("largest_asset_label_bytes", bytes)
      end
    end
  end

  defp measure_site_labels(_), do: :ok

  defp with_site_stats(result, nil), do: result
  defp with_site_stats({:ok, a, d, b, att}, stats), do: {:ok, a, d, b, {:sets, att, stats}}
  defp with_site_stats(error, _), do: error

  defp candidate(
         opportunity,
         sessions,
         state,
         asset,
         requests,
         policy,
         refinement,
         separation,
         state_at,
         shared?
       ) do
    {:ok, activities, decisions, balances, cache} = state
    request = requests[opportunity["request_id"]]

    request =
      if opportunity[:fixed_session],
        do: %{request | duration_s: opportunity["ends_at_s"] - opportunity["starts_at_s"]},
        else: request

    available = balances[asset.id]

    missing =
      for {key, cost} <- request.resource_costs,
          cost > 0 and not Map.has_key?(available, key),
          do: key

    insufficient =
      for {key, cost} <- request.resource_costs, cost > Map.get(available, key, 0), do: key

    skip =
      cond do
        not shared? and Enum.any?(activities, &(&1["request_id"] == request.id)) ->
          "request_already_scheduled"

        missing != [] ->
          "undeclared_resource_budget"

        insufficient != [] ->
          "insufficient_resource_budget"

        true ->
          nil
      end

    result =
      if skip do
        {:rejected, skip, %{"status" => "not_evaluated"}, cache}
      else
        select_start(
          asset,
          request,
          opportunity,
          activities,
          sessions[{asset.id, request.id}],
          policy,
          refinement,
          separation,
          state_at,
          cache
        )
      end

    decision = %{
      "opportunity_id" => opportunity["id"],
      "request_id" => request.id,
      "asset_id" => asset.id,
      "resource_ids" => Enum.sort(Enum.uniq(missing ++ insufficient))
    }

    case result do
      {:selected, start, profile, assessment, cache} ->
        activity = %{
          "id" => opportunity[:session_id] || "activity:#{opportunity["id"]}",
          "opportunity_id" => opportunity["id"],
          "request_id" => request.id,
          "asset_id" => asset.id,
          "type" => request.activity_type,
          "starts_at_s" => start,
          "ends_at_s" => start + request.duration_s,
          "value" => request.value,
          "resource_costs" => request.resource_costs,
          "attitude_profile" => profile,
          "pointing_law" =>
            Tracking.specification(
              request,
              sessions[{asset.id, request.id}],
              policy.assets[asset.id].pointing_configurations[request.model],
              policy.derivative_step_s
            ),
          "path_evidence" =>
            Map.get(assessment, "activity_path_evidence", %{"status" => "not_enabled"}),
          "attitude_frame" => %{
            "name" => Atom.to_string(hd(asset.trajectory.states).frame.name),
            "center" => Atom.to_string(hd(asset.trajectory.states).frame.center),
            "orientation" => Atom.to_string(hd(asset.trajectory.states).frame.orientation)
          },
          "attitude_status" => "supported_by_sampled_kinematic_model"
        }

        remaining =
          Enum.reduce(request.resource_costs, available, fn {key, cost}, acc ->
            Map.update(acc, key, 0.0, &(&1 - cost))
          end)

        decision =
          proposal_decision(
            decision,
            "selected",
            Map.delete(assessment, "activity_path_evidence")
          )

        {:cont,
         {:ok, [activity | activities], [decision | decisions],
          Map.put(balances, asset.id, remaining), cache}}

      {:rejected, reason, assessment, cache} ->
        {:cont,
         {:ok, activities,
          [
            proposal_decision(decision, reason, assessment)
            | decisions
          ], balances, cache}}

      {:error, reason, _cache} ->
        {:halt, {:error, {:attitude_analysis_failed, asset.id, request.id, reason}}}
    end
  end

  # Only the current asset's immutable model tables are consulted by a
  # proposal. Preparation never inserts a sample or charges an evaluation.
  # Keep all mutable state (including cache eviction order) across assets.
  @doc false
  def proposals(
        store,
        sources,
        requests,
        policy,
        scene,
        options,
        refinement,
        separation,
        state_at,
        cache
      ) do
    assets = Map.new(sources, &{&1.id, &1})
    requests = Map.new(requests, &{&1.id, &1})
    cache = Map.merge(cache, %{values: %{}, evaluations: 0, path: nil, resource: nil})

    cache =
      if refinement.path_state || refinement.interval_checks != [],
        do: Map.put(cache, :limb_refinement, refinement),
        else: cache

    Orbital.MissionAnalysis.Scheduling.SharedDemand.fold_routes(
      store,
      scene,
      options,
      separation,
      requests,
      {:ok, [], [], %{}, cache},
      fn rows, sessions, {:ok, prior, decisions, balances, cache} = state ->
        case rows do
          [] ->
            evaluate_group(rows, sessions, state, nil)

          [first | _] ->
            id = first["asset_id"]
            asset = Orbital.MissionAnalysis.Asset.Source.fetch!(Map.fetch!(assets, id))

            path =
              PathRunner.prepare(
                project(policy.path_constraints, id),
                %{id => asset},
                Map.values(requests),
                scene
              )

            resource =
              ResourceRunner.prepare(
                project(policy.resources, id),
                %{id => asset},
                requests,
                %{},
                scene,
                policy.path_constraints
              )

            balances = Map.put(balances, id, asset.resource_budgets)
            cache = bind_models(cache, path, resource)

            policy =
              Orbital.MissionAnalysis.Attitude.Detours.bind_asset(
                policy,
                asset,
                path,
                refinement,
                state_at
              )

            evaluate_group(rows, sessions, {:ok, prior, decisions, balances, cache}, fn row,
                                                                                        sessions,
                                                                                        state ->
              candidate(
                row,
                sessions,
                state,
                asset,
                requests,
                policy,
                refinement,
                separation,
                state_at,
                true
              )
            end)
        end
      end
    )
    |> compact_proposals(scene, state_at)
  end

  defp project(nil, _), do: nil
  defp project(policy, id), do: %{policy | assets: Map.take(policy.assets, [id])}

  defp bind_models(cache, path, resource) do
    path =
      if cache.path,
        do: Map.merge(cache.path, Map.take(path, [:policy, :sessions, :phase_rules])),
        else: path

    resource =
      if cache.resource,
        do: Map.merge(cache.resource, Map.take(resource, [:policy, :prepared, :requests])),
        else: resource

    %{cache | path: path, resource: resource}
  end

  @proposal_only [
    :phase_transfers,
    :activity_inputs,
    :route_screens,
    :wheel_prefixes,
    :resource_prefix,
    :battery_checkpoints,
    :energy_screen,
    :resource_mesh
  ]

  # Do not copy the fleet sampler, policy or per-asset preparation back
  # through the mailbox. The caller has the fully validated versions.
  defp compact_proposals({:ok, activities, decisions, balances, cache}, scene, state_at) do
    cache =
      Map.drop(
        cache,
        @proposal_only ++
          [
            :path_source,
            :idle_horizon_source,
            :idle_battery_source,
            :limb_refinement
          ]
      )

    # There is exactly one proposal sampler. Rebind its cached contact
    # searches to the caller's matching sampler without copying a fleet
    # closure for every model.
    cache =
      Map.update(cache, :resource_boundary_searches, %{}, fn searches ->
        Map.new(searches, fn {key, [{^state_at, result}]} -> {key, result} end)
      end)

    # Physical evaluations are consulted only by Tracking.tracking during
    # selection. Final resource replay calls sample/orientation exclusively
    # for booked request pairs. Keep those hits and every charge already made.
    booked = MapSet.new(activities, &{&1["asset_id"], &1["request_id"]})

    values =
      for {{:orientation, asset, request, _} = key, value} <- cache.values,
          MapSet.member?(booked, {asset, request}),
          into: %{},
          do: {key, value}

    cache = %{cache | values: values}
    cache = update_in(cache.route_sessions, &DiscoveryBatch.pack_sessions(&1, scene))

    cache =
      if Enum.any?(Map.get(cache, :proposal_bounds, %{}), fn {_, v} -> match?(%{path: _}, v) end) do
        cache
        |> put_in([:path, :values], %{})
        |> update_in([:proposal_bounds], fn bounds ->
          Map.new(bounds, fn {id, data} -> {id, data && Map.take(data, [:path, :ledger])} end)
        end)
      else
        cache
      end

    path = cache.path && Map.drop(cache.path, [:policy, :sessions, :phase_rules])

    resource =
      cache.resource && Map.drop(cache.resource, [:policy, :prepared, :requests, :sessions])

    cache = %{cache | path: path, resource: resource}
    {:ok, activities, decisions, balances, cache}
  end

  defp compact_proposals(error, _, _), do: error

  defp join_proposals(store, scene, state_at, {:ok, [], [], initial_balances, initial}) do
    with {:ok, activities, decisions, balances, cache} <- Frontier.await(store) do
      cache =
        update_in(cache.resource_boundary_searches, fn searches ->
          Map.new(searches, fn {key, result} -> {key, [{state_at, result}]} end)
        end)

      sessions =
        Map.new(cache.route_sessions, fn {k, v} ->
          {k, DiscoveryBatch.restore_session(v, scene)}
        end)

      cache = bind_models(%{cache | route_sessions: sessions}, initial.path, initial.resource)

      cache =
        if cache.resource,
          do: put_in(cache, [:resource, :sessions], cache.route_sessions),
          else: cache

      {:ok, activities, decisions, Map.merge(initial_balances, balances),
       Map.merge(initial, cache)}
    end
  end

  # Standby envelopes depend only on the asset and horizon. Only the ledger
  # depends on the staged prefix. Keep the original proof for each booked asset.
  defp rollback_set(original, trial) do
    bounds = Map.get(original, :proposal_bounds, %{})

    bounds =
      Enum.reduce(Map.get(trial, :proposal_bounds, %{}), bounds, fn {id, prepared}, acc ->
        Map.put_new_lazy(acc, id, fn -> Map.delete(prepared, :ledger) end)
      end)

    cache = Map.put(%{original | evaluations: trial.evaluations}, :proposal_bounds, bounds)

    Enum.reduce([:path, :resource], cache, fn key, acc ->
      if is_map(trial[key]) and Map.has_key?(trial[key], :evaluations),
        do: put_in(acc, [key, :evaluations], trial[key].evaluations),
        else: acc
    end)
  end

  defp reduce_candidates(
         {:contacts, rows, policy},
         requests,
         separation,
         initial,
         sessions,
         evaluate
       ) do
    Orbital.MissionAnalysis.Scheduling.Contacts.run(
      rows,
      requests,
      sessions,
      policy,
      separation,
      initial,
      prefix_evaluator(sessions, evaluate)
    )
  end

  defp reduce_candidates(
         {:sets, rows, options, sessions, state_at, assets},
         requests,
         separation,
         initial,
         _,
         evaluate
       ) do
    Orbital.MissionAnalysis.Scheduling.SiteSets.run(
      rows,
      requests,
      assets,
      sessions,
      options,
      separation,
      state_at,
      initial,
      prefix_evaluator(sessions, evaluate),
      &rollback_set/2
    )
  end

  defp reduce_candidates(
         {:feedback, store, scene, options},
         requests,
         separation,
         initial,
         _,
         evaluate
       ) do
    Orbital.MissionAnalysis.Scheduling.SharedDemand.fold_routes(
      store,
      scene,
      options,
      separation,
      requests,
      initial,
      &evaluate_group(&1, &2, &3, evaluate)
    )
  end

  defp reduce_candidates(rows, _, _, initial, sessions, evaluate),
    do: Enum.reduce_while(rows, initial, &evaluate.(&1, sessions, &2))

  defp prefix_evaluator(sessions, evaluate) do
    fn row, {:ok, a, d, b, cache} ->
      Budget.count_stage("site_evaluator_calls")

      # Each resource fold checks the exact prefix at each cadence. Keep
      # separate labels across interleaved assets, publishing only on commit.
      id = row["asset_id"]
      prefixes = Map.get(cache, :site_prefixes, %{})
      cache = Map.put(cache, :resource_prefix, Map.get(prefixes, id, %{}))

      case evaluate.(row, sessions, {:ok, a, d, b, cache}) do
        {:cont, {:ok, acts, [decision | _] = decisions, balances, next}} ->
          prefixes =
            if decision["reason"] == "selected",
              do: Map.put(prefixes, id, next.resource_prefix),
              else: prefixes

          next =
            next
            |> Map.drop([:resource_prefix, :resource_mesh])
            |> Map.put(:site_prefixes, prefixes)

          {:cont, {:ok, acts, decisions, balances, next}}

        other ->
          other
      end
    end
  end

  defp evaluate_group(rows, sessions, {:ok, prior, decisions, balances, cache}, evaluate) do
    all = Map.merge(Map.get(cache, :route_sessions, %{}), sessions)

    cache =
      cache |> Map.put(:route_sessions, all) |> Map.drop([:resource_prefix, :resource_mesh])

    cache = if cache.resource, do: put_in(cache.resource.sessions, all), else: cache
    state = {:ok, prior, decisions, balances, cache}

    case Enum.reduce_while(rows, state, &evaluate.(&1, sessions, &2)) do
      {:ok, activities, _, _, _} = next ->
        {:ok, next, Enum.take(activities, length(activities) - length(prior))}

      error ->
        error
    end
  end

  defp proposal_decision(decision, reason, assessment) do
    Map.merge(decision, %{"reason" => reason, "attitude_assessment" => assessment})
  end

  defp finish_paths(assets, policy, state_at, result, cache) do
    {bounds, clean} = Map.pop(cache, :proposal_bounds, %{})

    clean = Map.drop(clean, @proposal_only)

    reports = standby_reports(bounds)

    if cache[:route_trial] == true and result.activities != [] and map_size(assets) == 1 and
         map_size(reports) == 1 do
      # A bounded trial has exactly one asset. seed_protected checked every
      # acquisition, activity, return and tail against the complete draft.
      # Only the winning path will be materialised and checked again.
      trial = Map.merge(result, %{transitions: [], horizon: %{"status" => "supported"}})
      finish_resources(assets, policy, state_at, trial, PathRunner.release(cache))
    else
      # Independently rebuild the commanded motion. Do not carry forward
      # sampled rule entries or interval evidence from proposal checks.
      clean =
        if map_size(reports) > 0 do
          clean |> put_in([:path, :values], %{}) |> Map.put(:standby_reports, reports)
        else
          clean
        end

      with {:ok, transitions, clean} <-
             final_transitions(result.activities, policy, assets, state_at, clean) do
        finish_horizon(
          assets,
          policy,
          state_at,
          Map.put(result, :transitions, transitions),
          clean
        )
      end
    end
  end

  defp standby_reports(bounds) do
    for {id, %{path: proof} = prepared} <- bounds, into: %{} do
      {id, Map.put(proof, "energy", Map.get(prepared, :ledger, :null))}
    end
  end

  defp finish_horizon(assets, policy, state_at, result, cache) do
    # The continuation captures only final output, not the incoming cache. The
    # horizon loop can retire each asset without the caller retaining old versions.
    started = System.monotonic_time(:microsecond)

    Horizon.finish(
      assets,
      result.activities,
      policy,
      state_at,
      PathRunner.begin_horizon(cache),
      fn horizon, cache ->
        Orbital.MissionAnalysis.Budget.record_stage("final_horizon", started)

        finish_resources(
          assets,
          policy,
          state_at,
          Map.put(result, :horizon, horizon),
          PathRunner.release(cache)
        )
      end
    )
  end

  defp finish_resources(assets, policy, state_at, result, cache) do
    started = System.monotonic_time(:microsecond)
    result_resources = ResourceRunner.finish(assets, result.activities, policy, state_at, cache)
    Orbital.MissionAnalysis.Budget.record_stage("final_resources", started)

    with {:ok, resources, cache} <- result_resources do
      report = %{
        "resource_feasibility" => resources,
        "planning_status" => planning_status(result.horizon, resources),
        "horizon_coverage" => result.horizon,
        "model_evaluation_count" => cache.evaluations,
        "path_constraints" => PathRunner.describe(cache.path),
        "path_status" =>
          cond do
            result.horizon != :null -> result.horizon["status"]
            cache.path == nil -> "not_enabled"
            result.activities == [] -> "no_scheduled_path"
            true -> "supported_at_tested_epochs"
          end,
        "transitions" => result.transitions,
        "limits" => [
          "activity profiles and physical eligibility are sampled, not continuously certified",
          "initial state, mount transforms and roll rules are declared assumptions",
          "motion phases are a constructed kinematic path, not spacecraft commands or actuator validation"
        ]
      }

      report =
        Timeline.summarize(report, policy)
        |> Orbital.MissionAnalysis.Attitude.Detours.summarize(policy, result.decisions)

      reports = cache[:standby_reports] || standby_reports(cache[:proposal_bounds] || %{})

      report =
        if map_size(reports) > 0,
          do: Map.put(report, "standby_certificates", reports),
          else: report

      case audit(result.activities, cache[:standby_reports] || %{}, result.horizon, resources) do
        :ok ->
          report =
            if cache[:route_sessions],
              do: Map.put(report, :route_sessions, cache.route_sessions),
              else: report

          {:ok, result.activities, Enum.reverse(result.decisions), result.balances, report}

        error ->
          error
      end
    end
  end

  @doc false
  def audit(activities, reports, horizon, resources) do
    Enum.reduce_while(activities, :ok, fn activity, _ ->
      id = activity["asset_id"]

      if Map.has_key?(reports, id) and
           (get_in(horizon, ["assets", id, "status"]) != "supported" or
              (resources != :null and get_in(resources, ["assets", id, "status"]) != "supported")) do
        {:halt, {:error, {:standby_audit_disagreement, id}}}
      else
        {:cont, :ok}
      end
    end)
  end

  @doc false
  def screen_slots(runtime, asset, slots, state_at) do
    limits = runtime.policy.assets[asset.id]

    if Horizon.readiness(asset, runtime.policy) || is_nil(limits) || limits.initial == :unknown do
      {[], fn _, _ -> false end, fn _ -> false end, nil}
    else
      screen_limits = if limits[:agility], do: Map.delete(limits, :agility), else: limits
      initial = Motion.route_endpoint(Timeline.initial(limits.initial), screen_limits, :brake)
      terminal = runtime.policy.horizon.terminals[asset.id]

      destination =
        Motion.route_endpoint(
          %{
            "quaternion_wxyz" => Tuple.to_list(terminal.quaternion),
            "angular_velocity_inertial_deg_s" =>
              Tuple.to_list(Map.get(terminal, :angular_velocity_deg_s, {0, 0, 0}))
          },
          screen_limits,
          :ramp
        )

      stop = Orbital.Foundation.Epoch.to_seconds(runtime.policy.horizon.stop)

      slots = Enum.filter(slots, &Map.has_key?(limits.pointing_configurations, &1.request.model))

      {slots, _cache} =
        Enum.map_reduce(slots, runtime.initial_cache, fn slot, cache ->
          r = slot.request
          config = limits.pointing_configurations[r.model]
          session = Map.fetch!(runtime.sessions, {asset.id, r.id})

          endpoint = fn t, side, cache ->
            case Tracking.sample(asset, r, session, t, config, runtime.policy, state_at, cache) do
              {:ok, p, c} -> {Motion.route_endpoint(p, screen_limits, side), p, c}
              {:unknown, _, c} -> {nil, nil, c}
              {:error, why, _} -> throw({:route_pointing_failed, why})
            end
          end

          {first, entry, cache} = endpoint.(slot.start, :ramp, cache)
          {last, exit, cache} = endpoint.(slot.stop, :brake, cache)
          {Map.merge(slot, %{first: first, last: last, entry: entry, exit: exit}), cache}
        end)

      slots = Enum.filter(slots, &(&1.first && &1.last))
      # The return-to-terminal time applies only to the last arc. An
      # intermediate tracking state could brake on a different earlier arc.
      fits = fn
        nil, s ->
          initial &&
            Motion.route_arc?(
              initial,
              s.first,
              s.start - Orbital.Foundation.Epoch.to_seconds(limits.initial.epoch),
              limits
            )

        prior, s ->
          Motion.route_arc?(prior.last, s.first, s.start - prior.stop, limits)
      end

      finish = fn s ->
        destination && Motion.route_arc?(s.last, destination, stop - s.stop, limits)
      end

      probe = fn prior, slot, cache ->
        source =
          if prior,
            do: Motion.Wait.activity_end(prior.exit, runtime.policy, asset.id, prior.request.id),
            else: Timeline.initial(limits.initial)

        case Motion.acquire(source, slot.entry, limits, slot.request.id) do
          {:infeasible, reason} -> {timing_witness("incoming", slot.start, reason), cache}
          {:ok, plan} -> PathRunner.probe(asset, plan, state_at, cache)
        end
      end

      case limits do
        %{agility: %{dependent: true}} ->
          relaxed = fn p, q, gap ->
            Budget.count_stage("wheel_relaxed_screens")

            Orbital.Foundation.Quaternion.distance_deg(p["quaternion_wxyz"], q["quaternion_wxyz"]) <=
              limits.max_rate_deg_s * gap + 1.0e-9
          end

          start = Timeline.initial(limits.initial)
          dest = %{"quaternion_wxyz" => Tuple.to_list(terminal.quaternion)}

          {slots,
           fn prior, s ->
             p = if prior, do: prior.exit, else: start
             not is_nil(initial) and relaxed.(p, s.entry, s.start - p["epoch_s"])
           end, fn s -> not is_nil(destination) and relaxed.(s.exit, dest, stop - s.stop) end,
           nil}

        %{agility: _} ->
          source = fn s ->
            if s,
              do: Motion.Wait.activity_end(s.exit, runtime.policy, asset.id, s.request.id),
              else: Timeline.initial(limits.initial)
          end

          {slots,
           fn prior, s ->
             Budget.count_stage("wheel_exact_screens")
             match?({:ok, _}, Motion.acquire(source.(prior), s.entry, limits, s.request.id))
           end,
           fn s ->
             Budget.count_stage("wheel_exact_screens")
             match?({:ok, _}, Horizon.transition(asset, source.(s), runtime.policy))
           end, probe}

        _ ->
          {slots, fits, finish, probe}
      end
    end
  end

  @doc false
  def replay_trial(runtime, bookings, refinement, separation, state_at) do
    runtime = put_in(runtime, [:initial_cache, :route_trial], true)
    replay = fn r -> replay_bookings(r, bookings, refinement, separation, state_at) end
    cache = runtime.initial_cache
    policies = Enum.reject([runtime.policy.path_constraints, runtime.policy.resources], &is_nil/1)
    multi = Enum.any?(policies, &(length(&1.sample_steps_s) > 1))

    pure =
      is_nil(cache.resource) or
        Enum.all?(cache.resource.prepared, fn {_, models} ->
          Enum.all?(models, &Orbital.MissionAnalysis.Resource.Model.reusable?/1)
        end)

    if bookings == [] or not multi or not pure do
      Orbital.MissionAnalysis.Budget.time_stage("full_replay", fn -> replay.(runtime) end)
    else
      narrow = fn p -> if p, do: %{p | sample_steps_s: [Enum.max(p.sample_steps_s)]} end
      path = narrow.(runtime.policy.path_constraints)
      resources = narrow.(runtime.policy.resources)

      screened = %{
        runtime
        | policy: %{runtime.policy | path_constraints: path, resources: resources},
          initial_cache: %{
            cache
            | path: if(cache.path, do: %{cache.path | policy: path}),
              resource: if(cache.resource, do: %{cache.resource | policy: resources})
          }
      }

      coarse =
        Orbital.MissionAnalysis.Budget.time_stage("coarse_replay", fn -> replay.(screened) end)

      case coarse do
        {:ok, _, _, _, %{"planning_status" => "supported"}} ->
          full =
            Orbital.MissionAnalysis.Budget.time_stage("full_replay", fn -> replay.(runtime) end)

          unless match?({:ok, _, _, _, %{"planning_status" => "supported"}}, full),
            do: Orbital.MissionAnalysis.Budget.count_stage("full_failures_after_screen")

          full

        other ->
          other
      end
    end
  end

  @doc false
  def replay_bookings(runtime, bookings, refinement, separation, state_at) do
    # The same booking can follow different prefixes in different drafts.
    cache =
      runtime.initial_cache |> Map.delete(:wheel_prefixes) |> Map.put(:route_replay, true)

    runtime = %{runtime | initial_cache: cache}

    with {:ok, activities, decisions, balances, report} <-
           evaluate(
             Map.put(runtime, :route_replay, true),
             [],
             refinement,
             separation,
             state_at,
             bookings,
             true
           ) do
      activities = Enum.map(activities, &Map.delete(&1, "protected"))
      decisions = Enum.map(decisions, &Map.put(&1, "reason", "selected"))
      {:ok, activities, decisions, balances, report}
    end
  end

  defp seed_protected(_runtime, [], _refinement, _separation, _state_at, cache),
    do: {:ok, [], [], cache}

  defp seed_protected(runtime, protected, refinement, separation, state_at, cache) do
    # Build every protected profile first. Neighbor/terminal checks must see the
    # complete reservation set, not an individually checked partial prefix.
    prepared =
      review_bookings(runtime, protected, {:ok, [], cache}, fn p, {:ok, drafts, cache} ->
        asset = runtime.assets[p["asset_id"]]
        request = runtime.requests[p["request_id"]]
        limits = runtime.policy.assets[asset.id]

        reason =
          cond do
            runtime.policy.horizon == nil ->
              :protected_horizon_required

            p["starts_at_s"] < Orbital.Foundation.Epoch.to_seconds(runtime.policy.horizon.start) or
                p["ends_at_s"] > Orbital.Foundation.Epoch.to_seconds(runtime.policy.horizon.stop) ->
              :protected_outside_horizon

            limits == nil ->
              :attitude_configuration_missing

            Horizon.readiness(asset, runtime.policy) != nil ->
              Horizon.readiness(asset, runtime.policy)

            not Map.has_key?(limits.pointing_configurations, request.model) ->
              :pointing_configuration_missing

            not function_exported?(request.model, :pointing_law, 2) ->
              :pointing_model_unavailable

            true ->
              nil
          end

        if reason do
          kind =
            if reason in [:protected_horizon_required, :protected_outside_horizon],
              do: :protected_activity_unsupported,
              else: :protected_activity_unknown

          {:halt, booking_error(runtime, p["opportunity"]["id"], kind, request.id, reason, %{})}
        else
          case Tracking.tracking(
                 asset,
                 request,
                 runtime.sessions[{asset.id, request.id}],
                 p["starts_at_s"],
                 p["ends_at_s"],
                 limits.pointing_configurations[request.model],
                 runtime.policy,
                 refinement,
                 state_at,
                 cache
               ) do
            {:ok, profile, cache} ->
              draft =
                Commitments.activity(p, request)
                |> Map.merge(%{
                  "attitude_profile" => profile,
                  "protected" => true,
                  "pointing_law" =>
                    Tracking.specification(
                      request,
                      runtime.sessions[{asset.id, request.id}],
                      limits.pointing_configurations[request.model],
                      runtime.policy.derivative_step_s
                    ),
                  "attitude_frame" => %{
                    "name" => Atom.to_string(hd(asset.trajectory.states).frame.name),
                    "center" => Atom.to_string(hd(asset.trajectory.states).frame.center),
                    "orientation" => Atom.to_string(hd(asset.trajectory.states).frame.orientation)
                  },
                  "attitude_status" => "supported_by_sampled_kinematic_model"
                })

              {:cont, {:ok, drafts ++ [draft], cache}}

            {status, reason, _} when status in [:unknown, :infeasible, :error] ->
              kind =
                case status do
                  :unknown -> :protected_activity_unknown
                  :error -> :protected_activity_evaluation_failed
                  :infeasible -> :protected_activity_unsupported
                end

              {:halt,
               booking_error(runtime, p["opportunity"]["id"], kind, request.id, reason, %{})}
          end
        end
      end)

    with {:ok, drafts, cache} <- prepared do
      checked =
        review_bookings(runtime, drafts, {:ok, [], [], cache}, fn a,
                                                                  {:ok, activities, decisions,
                                                                   cache} ->
          asset = runtime.assets[a["asset_id"]]
          request = runtime.requests[a["request_id"]]

          neighbors =
            drafts
            |> Enum.filter(&(&1["asset_id"] == asset.id and &1["id"] != a["id"]))
            |> Enum.sort_by(& &1["starts_at_s"])

          config = runtime.policy.assets[asset.id].pointing_configurations[request.model]

          case try_start(
                 asset,
                 request,
                 runtime.sessions[{asset.id, request.id}],
                 a["starts_at_s"],
                 neighbors,
                 config,
                 runtime.policy,
                 refinement,
                 separation,
                 state_at,
                 cache,
                 :paths_only
               ) do
            {:ok, profile, details, cache} ->
              a =
                Map.merge(a, %{
                  "attitude_profile" => profile,
                  "path_evidence" =>
                    get_in(details, ["path_checks", "activity"]) || %{"status" => "not_enabled"}
                })

              assessment = %{
                "status" => "supported_by_sampled_kinematic_model",
                "tested_start_count" => 1,
                "attempts" => [
                  Map.merge(PathRunner.brief_details(details), %{
                    "start_s" => a["starts_at_s"],
                    "status" => "supported"
                  })
                ]
              }

              decision = Commitments.decision(a) |> Map.put("attitude_assessment", assessment)
              {:cont, {:ok, activities ++ [a], decisions ++ [decision], cache}}

            {status, reason, details, _} when status in [:unknown, :infeasible] ->
              reason =
                case reason do
                  :incoming_transition -> torque_failure(reason, details["incoming"], "incoming")
                  :outgoing_transition -> torque_failure(reason, details["outgoing"], "outgoing")
                  other -> other
                end

              kind =
                if status == :unknown,
                  do: :protected_activity_unknown,
                  else: :protected_activity_unsupported

              {:halt,
               booking_error(runtime, a["opportunity_id"], kind, request.id, reason, details)}

            {:error, reason, _} ->
              {:halt, {:error, {:protected_activity_evaluation_failed, request.id, reason}}}
          end
        end)

      with {:ok, activities, decisions, cache} <- checked do
        if(Map.get(runtime, :route_replay), do: [], else: activities)
        |> Enum.group_by(& &1["asset_id"])
        |> Enum.sort()
        |> Enum.reduce_while({:ok, activities, decisions, cache}, fn {id, timeline},
                                                                     {:ok, activities, decisions,
                                                                      cache} ->
          case ResourceRunner.assess(
                 runtime.assets[id],
                 timeline,
                 runtime.policy,
                 state_at,
                 cache
               ) do
            {:ok, evidence, cache} ->
              if evidence["status"] in ["supported", "not_enabled"],
                do: {:cont, {:ok, activities, decisions, cache}},
                else:
                  {:halt,
                   {:error,
                    {if(evidence["status"] == "unknown",
                       do: :protected_resources_unknown,
                       else: :protected_resources_unsupported
                     ), id, ResourceRunner.brief(evidence)}}}

            {:error, reason, _} ->
              {:halt, {:error, {:protected_resources_evaluation_failed, id, reason}}}
          end
        end)
      end
    end
  end

  defp review_bookings(%{route_replay: true}, rows, initial, check) do
    Enum.reduce_while(rows, {initial, []}, fn row, {acc, issues} ->
      case check.(row, acc) do
        {:cont, next} ->
          {:cont, {next, issues}}

        {:halt, {:error, {:booking_rejected, id, failure}}} ->
          {:cont, {acc, [{id, failure} | issues]}}

        {:halt, error} ->
          {:halt, {error, []}}
      end
    end)
    |> case do
      {result, []} -> result
      {_, issues} -> {:error, {:bookings_rejected, Enum.reverse(issues)}}
    end
  end

  defp review_bookings(_, rows, initial, check), do: Enum.reduce_while(rows, initial, check)

  defp booking_error(_, _, :protected_activity_evaluation_failed = kind, request, reason, _),
    do: {:error, {kind, request, reason}}

  defp booking_error(%{route_replay: true}, id, kind, _request, reason, details) do
    checks = Map.get(details, "path_checks", %{})

    scope =
      case Enum.find(checks, fn {_k, p} -> p["status"] in ["unknown", "violated"] end) do
        {name, _} ->
          name

        nil ->
          case reason do
            :incoming_transition -> "incoming"
            :outgoing_transition -> "outgoing"
            _ -> "activity"
          end
      end

    {:error,
     {:booking_rejected, id,
      %{
        "status" => if(kind == :protected_activity_unknown, do: "unknown", else: "violated"),
        "scope" => scope,
        "reason" => Orbital.MissionAnalysis.Scheduling.Explanation.reason_code(reason),
        "phase" => Map.get(details, "failing_phase", :null),
        "rule_ids" => Map.get(details, "failing_rules", [])
      }}}
  end

  defp booking_error(_, _, kind, request, reason, _), do: {:error, {kind, request, reason}}

  defp torque_failure(fallback, evidence, scope) do
    case evidence["rigid_body_torque"] do
      %{"status" => "violated"} = torque -> {:rigid_body_torque_exceeds_limit, scope, torque}
      _ -> fallback
    end
  end

  defp planning_status(:null, _), do: :null

  defp planning_status(horizon, resources) do
    statuses = [horizon["status"]] ++ if(resources == :null, do: [], else: [resources["status"]])

    cond do
      "violated" in statuses -> "violated"
      "unknown" in statuses -> "unknown"
      true -> "supported"
    end
  end

  defp validate_frames!(assets, policy) do
    Enum.each(policy.assets, fn {id, a} ->
      unless Map.has_key?(assets, id),
        do: raise(ArgumentError, "attitude policy names unknown asset #{id}")

      first = hd(assets[id].trajectory.states)

      if first.frame.orientation == :body_fixed,
        do: raise(ArgumentError, "attitude planning requires inertial axes")

      if a.initial !=
           :unknown and
           (not Frame.compatible?(a.initial.frame, first.frame) or
              a.initial.epoch.scale !=
                first.epoch.scale),
         do: raise(ArgumentError, "initial attitude frame and scale must match the asset")
    end)
  end

  defp select_start(
         asset,
         request,
         opportunity,
         activities,
         session,
         policy,
         refinement,
         separation,
         state_at,
         cache
       ) do
    limits = policy.assets[asset.id]

    cond do
      limits == nil ->
        unknown("attitude_configuration_missing", cache)

      limits.initial == :unknown ->
        unknown("initial_attitude_unknown", cache)

      policy.horizon != nil and Horizon.readiness(asset, policy) != nil ->
        unknown(Atom.to_string(Horizon.readiness(asset, policy)), cache)

      not Map.has_key?(limits.pointing_configurations, request.model) ->
        unknown("pointing_configuration_missing", cache)

      not function_exported?(request.model, :pointing_law, 2) ->
        unknown("pointing_model_unavailable", cache)

      true ->
        config = limits.pointing_configurations[request.model]

        start =
          if policy.horizon,
            do:
              max(
                opportunity["starts_at_s"],
                Orbital.Foundation.Epoch.to_seconds(policy.horizon.start)
              ),
            else: opportunity["starts_at_s"]

        stop =
          if policy.horizon,
            do:
              min(
                opportunity["ends_at_s"],
                Orbital.Foundation.Epoch.to_seconds(policy.horizon.stop)
              ) -
                request.duration_s,
            else: opportunity["ends_at_s"] - request.duration_s

        count = trunc(:math.floor(max(0, stop - start) / policy.search_step_s))
        truncated = count + 1 > policy.max_candidate_starts

        times =
          Enum.map(
            0..min(count, policy.max_candidate_starts - 1),
            &(start + &1 * policy.search_step_s)
          )

        {times, truncated} =
          if List.last(times) != stop and not truncated do
            if length(times) < policy.max_candidate_starts,
              do: {times ++ [stop], false},
              else: {times, true}
          else
            {times, truncated}
          end

        timeline =
          activities
          |> Enum.filter(&(&1["asset_id"] == asset.id))
          |> Enum.sort_by(& &1["starts_at_s"])

        times = if stop < start, do: [], else: times
        refusal = ResourceRunner.recorder_refusal(asset.id, request.id, policy, cache)

        Enum.reduce_while(times, {:search, [], cache}, fn t, {:search, attempts, cache} ->
          order = Checks.order(timeline, t, asset.id, cache)

          result =
            cond do
              cache[:singleton_service] && not cache.singleton_service.(request, asset.id, t) ->
                {:infeasible, :site_target_shortfall, %{}, cache}

              refusal && t + request.duration_s > t ->
                ResourceRunner.refuse_start(refusal, t, cache) |> Checks.finish(nil, %{})

              true ->
                try_start(
                  asset,
                  request,
                  session,
                  t,
                  timeline,
                  config,
                  policy,
                  refinement,
                  separation,
                  state_at,
                  cache,
                  order
                )
            end

          result =
            case result do
              {:ok, profile, details, cache} when order == :after_paths ->
                assess(asset, request, t, profile, timeline, policy, state_at, cache)
                |> Checks.finish(profile, details)

              other ->
                other
            end

          if policy.assets[asset.id][:keep_out] && Budget.timing?(),
            do: Orbital.MissionAnalysis.Attitude.Detours.count_attempt(result)

          case result do
            {:ok, profile, details, cache} ->
              attempt =
                Map.merge(PathRunner.brief_details(details), %{
                  "start_s" => t,
                  "status" => "supported"
                })

              {:halt,
               {:selected, t, profile,
                %{
                  "status" => "supported_by_sampled_kinematic_model",
                  "activity_path_evidence" =>
                    get_in(details, ["path_checks", "activity"]) || %{"status" => "not_enabled"},
                  "tested_start_count" => length(attempts) + 1,
                  "attempts" => Enum.reverse([attempt | attempts])
                }, cache}}

            {status, reason, details, cache} when status in [:infeasible, :unknown] ->
              attempt =
                Map.merge(PathRunner.brief_details(details), %{
                  "start_s" => t,
                  "status" => Atom.to_string(status),
                  "reason" => inspect(reason),
                  "reason_code" =>
                    Orbital.MissionAnalysis.Scheduling.Explanation.reason_code(reason)
                })

              {:cont, {:search, [attempt | attempts], cache}}

            {:error, reason, cache} ->
              {:halt, {:error, reason, cache}}
          end
        end)
        |> case do
          {:search, attempts, cache} ->
            unknown = truncated or Enum.any?(attempts, &(&1["status"] == "unknown"))

            {:rejected,
             if(unknown,
               do:
                 if(policy.resources,
                   do: "planning_feasibility_unknown",
                   else: "attitude_feasibility_unknown"
                 ),
               else:
                 if(policy.resources,
                   do: "planning_start_grid_infeasible",
                   else: "attitude_start_grid_infeasible"
                 )
             ),
             %{
               "status" => if(unknown, do: "unknown", else: "infeasible_on_tested_start_grid"),
               "search_truncated" => truncated,
               "tested_start_count" => length(attempts),
               "attempts" => Enum.reverse(attempts)
             }, cache}

          other ->
            other
        end
    end
  end

  defp prepare_bounds(
         asset,
         policy,
         %{standby_bounds: true} = refinement,
         state_at,
         %{idle_battery_source: {state_at, refinement}} = cache
       ) do
    bounds = Map.get(cache, :proposal_bounds, %{})

    if Map.has_key?(bounds, asset.id) or is_nil(policy.assets[asset.id][:wait_policy]) or
         is_nil(policy.horizon) or is_nil(cache.path) do
      cache
    else
      # The coarse screen and final cadence set must share the larger erosion.
      prepared =
        ReplayCache.prepare({:standby, asset.id}, fn ->
          Budget.time_stage("standby_preparation", fn ->
            Screening.standby(refinement, asset, policy, state_at, cache)
          end)
        end)

      Map.put(cache, :proposal_bounds, Map.put(bounds, asset.id, prepared))
    end
  end

  defp prepare_bounds(_, _, _, _, cache), do: cache

  defp try_start(
         asset,
         request,
         session,
         start,
         timeline,
         config,
         policy,
         refinement,
         separation,
         state_at,
         cache,
         order
       ) do
    stop = start + request.duration_s

    conflicts =
      Enum.filter(timeline, fn a ->
        not (stop + separation <= a["starts_at_s"] or start >= a["ends_at_s"] + separation)
      end)

    if conflicts != [] do
      {:infeasible, :asset_conflict,
       %{"conflicting_activities" => Enum.map(conflicts, &placement/1)}, cache}
    else
      cache = prepare_bounds(asset, policy, refinement, state_at, cache)
      {prefix, suffix} = Enum.split_while(timeline, &(&1["ends_at_s"] <= start))
      prior = List.last(prefix)
      following = List.first(suffix)
      neighbors = %{"previous" => placement(prior), "following" => placement(following)}
      limits = policy.assets[asset.id]
      dependent = match?(%{agility: %{dependent: true}}, limits)

      {source, cache} =
        cond do
          prior == nil ->
            {{:ok, Timeline.initial(limits.initial)}, cache}

          not dependent ->
            {{:ok, Timeline.finish(nil, prior, policy, asset.id)}, cache}

          true ->
            Timeline.cached_prefix(prefix, policy, asset.id, cache)
        end

      with {:ok, source} <- source,
           {:ok, first, cache} <-
             Tracking.sample(asset, request, session, start, config, policy, state_at, cache),
           {:ok, last, cache} <-
             Tracking.sample(asset, request, session, stop, config, policy, state_at, cache),
           {:continue, incoming, cache} <-
             acquire(asset, request, source, first, policy, state_at, cache) do
        # With external impulse the exit momentum needs the tracking
        # samples. Otherwise preserve the cheap gate before tracking.
        outgoing =
          if dependent do
            {:pending, suffix}
          else
            endpoint = Motion.Wait.activity_end(last, policy, asset.id, request.id)
            successor(endpoint, following, asset, policy)
          end

        details = %{"incoming" => brief(incoming), "timeline_neighbors" => neighbors}
        details = if dependent, do: details, else: Map.put(details, "outgoing", brief(outgoing))

        case {incoming, outgoing} do
          {{:infeasible, _}, _} ->
            {:infeasible, :incoming_transition, details, cache}

          {_, {:infeasible, _}} ->
            {:infeasible, :outgoing_transition, details, cache}

          _ ->
            fit(
              asset,
              request,
              session,
              {first, last},
              config,
              policy,
              refinement,
              state_at,
              cache,
              incoming,
              outgoing,
              following,
              details,
              order
            )
        end
      else
        {:infeasible, _} = failure ->
          {:infeasible, :incoming_transition,
           %{"incoming" => brief(failure), "timeline_neighbors" => neighbors}, cache}

        {:screened, reason, incoming, witness, cache} ->
          {:infeasible, reason,
           %{
             "incoming" => brief(incoming),
             "timeline_neighbors" => neighbors,
             "route_screen" => witness
           }, cache}

        {status, reason, cache} when status in [:infeasible, :unknown] ->
          {status, reason, %{}, cache}

        error ->
          error
      end
    end
  end

  defp successor(endpoint, following, asset, policy) do
    cond do
      following -> Timeline.acquire(endpoint, following, policy.assets[asset.id])
      policy.horizon -> Horizon.transition(asset, endpoint, policy)
      true -> {:ok, %{"status" => "no_successor"}}
    end
  end

  defp placement(nil), do: :null
  defp placement(a), do: Orbital.MissionAnalysis.Scheduling.Explanation.placement(a)

  defp check_suffix(asset, [a | rest], plan, policy, state_at, points, details, cache) do
    source = Timeline.finish(plan, a, policy, asset.id)

    next = successor(source, List.first(rest), asset, policy)

    case next do
      {:infeasible, _} ->
        {:infeasible, :outgoing_transition, Map.put(details, "outgoing", brief(next)), cache}

      {:ok, p} ->
        result =
          if rest == [],
            do: Horizon.check(asset, p, policy, state_at, cache),
            else: PathRunner.transition(asset, p, "outgoing_transition", state_at, cache)

        case result do
          {:ok, _, cache} when rest == [] ->
            {:ok, points, details, cache}

          {:ok, _, cache} ->
            check_suffix(asset, rest, p, policy, state_at, points, details, cache)

          {status, reason, evidence, cache} when status in [:infeasible, :unknown] ->
            {status, reason, put_in(details, ["path_checks", "outgoing"], evidence), cache}

          error ->
            error
        end
    end
  end

  defp acquire(asset, request, source, first, policy, state_at, cache) do
    retry_check(cache, :acquisition, fn -> {asset.id, request.id, source, first} end, fn ->
      acquire_uncached(asset, request, source, first, policy, state_at, cache)
    end)
  end

  # Only the immediate shorter retry shares this table. The source and entry
  # sample fix the acquisition. The path still runs after tracking, and its
  # key includes the complete plan. Never restore a previous trial's cache.
  defp retry_check(%{relay_retry: entries} = cache, kind, identity, check) do
    key = identity.()

    case entries[kind] do
      {^key, outcome} ->
        Budget.count_stage("relay_#{kind}_reused")
        Tuple.insert_at(outcome, tuple_size(outcome), cache)

      _ ->
        result = check.()
        index = tuple_size(result) - 1
        next = elem(result, index)
        entry = {key, Tuple.delete_at(result, index)}
        put_elem(result, index, put_in(next, [:relay_retry, kind], entry))
    end
  end

  defp retry_check(_, _, _, check), do: check.()

  defp acquire_uncached(asset, request, source, first, policy, state_at, cache) do
    started = if cache[:route_screens], do: System.monotonic_time(:microsecond)
    incoming = Motion.acquire(source, first, policy.assets[asset.id], request.id)

    if started do
      Budget.count_stage("arcs_screened")

      result =
        case incoming do
          {:infeasible, reason} ->
            witness = timing_witness("incoming", first["epoch_s"], reason)
            {:screened, :incoming_transition, incoming, witness, cache}

          {:ok, plan} ->
            case PathRunner.probe(asset, plan, state_at, cache) do
              {nil, cache} -> {:continue, incoming, cache}
              {witness, cache} -> {:screened, :path_constraint_violated, incoming, witness, cache}
            end
        end

      Budget.record_stage("arc_screen", started)
      result
    else
      {:continue, incoming, cache}
    end
  end

  # The route gate and physical checks use one pair of motion plans. A
  # witnessed refusal never constructs a tracking profile or samples a hold.
  defp fit(
         asset,
         request,
         session,
         {first, last} = endpoints,
         config,
         policy,
         refinement,
         state_at,
         cache,
         incoming,
         outgoing,
         following,
         details,
         order
       ) do
    start = first["epoch_s"]
    stop = last["epoch_s"]

    Budget.count_stage("tracking_trials")

    case Tracking.tracking(
           asset,
           request,
           session,
           start,
           stop,
           config,
           policy,
           refinement,
           state_at,
           cache,
           endpoints
         ) do
      {:ok, points, cache} ->
        {outgoing, details, suffix} =
          case outgoing do
            {:pending, suffix} ->
              a = %{
                "type" => request.activity_type,
                "request_id" => request.id,
                "attitude_profile" => points
              }

              endpoint = Timeline.finish(elem(incoming, 1), a, policy, asset.id)
              next = successor(endpoint, following, asset, policy)

              {next, Map.put(details, "outgoing", brief(next)), suffix}

            _ ->
              {outgoing, details, []}
          end

        with {:ok, next} <- outgoing,
             {:ok, _, checked, cache} <-
               check_paths(
                 asset,
                 request,
                 session,
                 start,
                 stop,
                 points,
                 incoming,
                 outgoing,
                 following,
                 config,
                 policy,
                 state_at,
                 details,
                 order,
                 cache
               ) do
          if suffix != [] && !cache[:route_replay] do
            check_suffix(asset, suffix, next, policy, state_at, points, checked, cache)
          else
            {:ok, points, checked, cache}
          end
        else
          {:infeasible, _} -> {:infeasible, :outgoing_transition, details, cache}
          other -> other
        end

      {status, reason, cache} when status in [:infeasible, :unknown] ->
        details =
          case reason do
            {:tracking_torque_exceeds_limit, _, assessment} ->
              Map.put(details, "tracking_torque", assessment)

            _ ->
              details
          end

        {status, reason, details, cache}

      error ->
        error
    end
  end

  defp timing_witness(scope, epoch, reason) do
    %{
      "scope" => scope,
      "phase" => "transition",
      "epoch_s" => epoch,
      "rule_id" => reason["reason"] || "transition_kinematics",
      "metrics" => Map.drop(reason, ["phases"])
    }
  end

  defp assess(asset, request, start, points, timeline, policy, state_at, cache) do
    candidate = %{
      "asset_id" => asset.id,
      "request_id" => request.id,
      "starts_at_s" => start,
      "ends_at_s" => start + request.duration_s,
      "attitude_profile" => points
    }

    proposed = Enum.sort_by([candidate | timeline], & &1["starts_at_s"])
    ResourceRunner.assess(asset, proposed, policy, state_at, cache)
  end

  # Only appends can run early. Insertions must check the outgoing path
  # and any dependent suffix before assessing the proposed timeline.
  defp check_paths(
         asset,
         request,
         session,
         start,
         stop,
         points,
         incoming,
         outgoing,
         nil,
         config,
         policy,
         state_at,
         details,
         {:before_paths, timeline},
         cache
       ) do
    trial = assess(asset, request, start, points, timeline, policy, state_at, cache)

    Checks.early(trial, cache, details, fn ctx ->
      check_paths(
        asset,
        request,
        session,
        start,
        stop,
        points,
        incoming,
        outgoing,
        nil,
        config,
        policy,
        state_at,
        details,
        :paths_only,
        ctx
      )
    end)
  end

  defp check_paths(
         asset,
         request,
         session,
         start,
         stop,
         points,
         {:ok, incoming},
         {:ok, outgoing},
         following,
         config,
         policy,
         state_at,
         details,
         order,
         cache
       )
       when order in [:paths_only, :after_paths] do
    at = fn t, cache ->
      Tracking.orientation(asset, request, session, t, config, policy, state_at, cache)
    end

    checks = [
      {"incoming",
       fn cache ->
         identity = fn ->
           PathRunner.transition_identity(asset, incoming, "incoming_transition", cache)
         end

         retry_check(cache, :incoming_path, identity, fn ->
           Budget.count_stage("incoming_path_checks")
           PathRunner.transition(asset, incoming, "incoming_transition", state_at, cache)
         end)
       end},
      {"activity",
       fn cache ->
         PathRunner.activity(asset, request, session, start, stop, at, state_at, cache)
       end}
    ]

    checks =
      if following,
        do:
          checks ++
            [
              {"outgoing",
               fn cache ->
                 PathRunner.transition(asset, outgoing, "outgoing_transition", state_at, cache)
               end}
            ],
        else:
          if(policy.horizon,
            do:
              checks ++
                [
                  {"terminal",
                   fn cache -> Horizon.check(asset, outgoing, policy, state_at, cache) end}
                ],
            else: checks
          )

    Enum.reduce_while(checks, {:ok, %{}, cache}, fn {scope, check}, {:ok, evidence, cache} ->
      case check.(cache) do
        {:ok, result, cache} ->
          {:cont, {:ok, Map.put(evidence, scope, result), cache}}

        {status, reason, result, cache} when status in [:unknown, :infeasible] ->
          details =
            if cache[:route_replay] do
              witness =
                Enum.find_value(result["levels"] || [], fn l ->
                  case l["first_issue"] do
                    %{"epoch_s" => _} = sample -> sample
                    _ -> nil
                  end
                end)

              plan = if scope == "incoming", do: incoming, else: outgoing

              phase =
                if witness && plan["phases"] && scope != "activity",
                  do: Motion.phase_at_epoch(plan, witness["epoch_s"])["kind"]

              rules =
                for rule <- (witness && witness["rules"]) || [],
                    rule["status"] in ["violated", "unknown"],
                    do: rule["rule_id"]

              Map.merge(details, %{"failing_phase" => phase || :null, "failing_rules" => rules})
            else
              details
            end

          {:halt,
           {status, reason, Map.put(details, "path_checks", Map.put(evidence, scope, result)),
            cache}}

        error ->
          {:halt, error}
      end
    end)
    |> case do
      {:ok, evidence, cache} -> {:ok, points, Map.put(details, "path_checks", evidence), cache}
      other -> other
    end
  end

  defp unknown(reason, cache),
    do:
      {:rejected, "attitude_feasibility_unknown",
       %{"status" => "unknown", "reason" => reason, "tested_start_count" => 0}, cache}

  defp brief({status, details}),
    do: Map.put(Map.drop(details, ["phases"]), "status", Atom.to_string(status))

  defp final_transitions(activities, policy, assets, state_at, cache) do
    activities
    |> Enum.group_by(& &1["asset_id"])
    |> Enum.sort()
    |> Enum.reduce_while({:ok, [], cache}, fn {id, timeline}, {:ok, all, cache} ->
      result =
        Enum.reduce_while(
          timeline,
          {:ok, [], Timeline.initial(policy.assets[id].initial), :null, cache},
          fn activity, {:ok, plans, source, source_id, cache} ->
            {:ok, transition} =
              Timeline.acquire(source, activity, policy.assets[id])

            case PathRunner.transition(
                   assets[id],
                   transition,
                   "final_transition",
                   state_at,
                   cache
                 ) do
              {:ok, evidence, cache} ->
                plan =
                  Map.merge(transition, %{
                    "asset_id" => id,
                    "from_activity_id" => source_id,
                    "to_activity_id" => activity["id"],
                    "path_evidence" => evidence
                  })

                {:cont,
                 {:ok, [plan | plans], Timeline.finish(transition, activity, policy, id),
                  activity["id"], cache}}

              {_, reason, _, _} ->
                {:halt, {:error, {:final_path_verification_failed, reason}}}

              {:error, reason, _} ->
                {:halt, {:error, {:final_path_verification_failed, reason}}}
            end
          end
        )

      case result do
        {:ok, plans, _, _, cache} -> {:cont, {:ok, all ++ Enum.reverse(plans), cache}}
        error -> {:halt, error}
      end
    end)
  end
end
