defmodule Orbital.MissionAnalysis.Resource.Runner do
  @moduledoc false
  alias Orbital.MissionAnalysis.Support.ReplayCache

  alias Orbital.MissionAnalysis.Resource.{
    Battery,
    BatteryCache,
    PhaseTransfer,
    DataStorage,
    Model,
    NativeGrid,
    Policy,
    Precompute,
    Strategy,
    TerminalBound,
    ThermalNetwork,
    Replay
  }

  alias Orbital.MissionAnalysis.Resource.Timeline, as: RecorderTimeline
  alias Orbital.Foundation.Arguments
  alias Orbital.MissionAnalysis.Attitude.{Horizon, Tracking, Timeline}
  alias Orbital.MissionAnalysis.Budget
  alias Orbital.Attitude.Motion
  alias Orbital.Foundation.Pointing
  alias Orbital.MissionAnalysis.Path.Result
  alias Orbital.Artifact.JsonSafety

  # On the paired fleet days, 180 s covered short maneuvers while avoiding long idle grids.
  @local_replay_limit_s 180

  def prepare(policy, assets, requests, sessions, context, path \\ nil)
  def prepare(nil, _, _, _, _, _), do: nil

  def prepare(%Policy{} = p, assets, requests, sessions, context, path) do
    prepared =
      Map.new(p.assets, fn {id, models} ->
        unless Map.has_key?(assets, id),
          do: raise(ArgumentError, "resource policy names unknown asset #{id}")

        entries =
          Enum.map(models, fn m ->
            for r <- Map.values(requests),
                Map.has_key?(assets[id].capabilities, r.model),
                key <- m.exclusive_cost_keys,
                Map.get(r.resource_costs, key, 0) > 0 do
              raise ArgumentError,
                    "dynamic resource #{m.id} overlaps static cost #{key} on request #{r.id}"
            end

            case m.module.prepare(assets[id], context, m.configuration) do
              {:ok, session, assumptions} when is_map(assumptions) ->
                initial = native_state!(m.module.initial(session))
                boundaries = m.module.boundaries(session)

                unless is_list(boundaries) and length(boundaries) <= 10000,
                  do: raise(ArgumentError, "resource boundaries must be a bounded list")

                Enum.each(
                  boundaries,
                  &Arguments.number!(&1, "resource boundary epoch", -1.0e12, 1.0e12)
                )

                %{
                  id: m.id,
                  module: m.module,
                  session: session,
                  initial: initial,
                  boundaries: boundaries,
                  assumptions: JsonSafety.normalize_input!(assumptions, "resource assumptions")
                }

              {:error, reason} ->
                throw({:resource_preparation_failed, id, m.id, reason})

              _ ->
                raise ArgumentError, "invalid resource preparation result"
            end
          end)

        entries =
          Enum.map(entries, fn
            %{module: module} = m
            when module in [Orbital.MissionAnalysis.Resource.Thermal, ThermalNetwork] ->
              Orbital.MissionAnalysis.Resource.Thermal.link(m, entries)

            m ->
              m
          end)

        ThermalNetwork.validate_pairs!(entries)
        modes = if path && path.assets[id], do: path.assets[id].modes, else: %{}
        validate_commands!(modes, entries)

        prepared =
          Enum.map(entries, fn entry ->
            session = order_session(entry, entries)
            Map.put(entry, :screen_order, Model.screen_order(entry.module, session, modes))
          end)

        {id, prepared}
      end)

    %{policy: p, prepared: prepared, requests: requests, sessions: sessions, evaluations: 0}
  end

  # A linked pack takes its temperature from the network on every step.
  # Supply the initial value only to the order callback, never to replay.
  defp order_session(
         %{module: Battery, id: id, session: %{circuit: %{temperature: nil}} = s},
         entries
       ) do
    temperature = ThermalNetwork.initial_battery_temperature(entries, id)
    put_in(s.circuit.temperature, temperature)
  end

  defp order_session(entry, _), do: entry.session

  defp validate_commands!(modes, entries) do
    for %{module: ThermalNetwork, session: s} <- entries, {_, parameters} <- modes do
      ThermalNetwork.Config.validate_mode!(s, parameters)
    end

    for {_, %{"sheddable_w" => _} = params} <- modes do
      for %{module: Battery, session: s} <- entries do
        Battery.Bus.loads(s.configuration, params, params["power_load_w"])
      end
    end

    for {_, %{"array_commands" => commands}} <- modes do
      unless is_map(commands),
        do: raise(ArgumentError, "expected array commands keyed by panel ID")

      for {id, command} <- commands do
        matches =
          for %{module: Battery, session: %{generation_session: %{drives: drives}}} <- entries,
              d = drives[id],
              do: d

        case matches do
          [d] -> Orbital.Attitude.Articulation.command!(d.joints, command)
          _ -> raise ArgumentError, "missing or ambiguous commanded array #{id}"
        end
      end
    end
  end

  @doc """
  Proves a constant activity mode impossible across the start grid in compact trials.
  After horizon readiness and site eligibility, this proof takes precedence over
  path failures and unknown paths. No path can repair the recorder violation.
  Direct trials default to screening. Disabling route screens forces replay.
  """
  def recorder_refusal(_, _, _, %{route_screens: false}), do: nil

  def recorder_refusal(
        id,
        request,
        %{resources: %{compact_replay: true}, path_constraints: %{assets: paths}},
        cache
      ) do
    with %{modes: modes, activity_modes: bindings} <- paths[id],
         name when is_binary(name) <- bindings[request] do
      Enum.find_value(cache.resource.prepared[id] || [], fn
        %{module: DataStorage, session: s, id: model} ->
          if proof = DataStorage.refusal(s, modes, name) do
            Map.merge(proof, %{
              "scope" => "resources",
              "model_id" => model,
              "phase" => "activity",
              "mode" => name
            })
          end

        _ ->
          nil
      end)
    else
      _ -> nil
    end
  end

  def recorder_refusal(_, _, _, _), do: nil

  def refuse_start(proof, epoch, cache) do
    {:screened, Map.put(proof, "epoch_s", epoch), charge(cache)}
  catch
    {:resource_evaluation_failed, reason, failed_cache} -> {:error, reason, failed_cache}
  end

  def assess(_asset, _timeline, %{resources: nil}, _state_at, cache),
    do: {:ok, %{"status" => "not_enabled"}, cache}

  def assess(asset, timeline, policy, state_at, cache) do
    assess(asset, timeline, policy, state_at, cache, nil)
  end

  defp assess(asset, timeline, policy, state_at, cache, proof) do
    reason = Horizon.readiness(asset, policy)

    cond do
      not Map.has_key?(cache.resource.prepared, asset.id) ->
        {:ok, unknown(policy, "resource_configuration_missing"), cache}

      reason != nil ->
        {:ok, unknown(policy, Atom.to_string(reason)), cache}

      timeline == [] and is_map(proof) ->
        {:ok, proof, charge(cache)}

      true ->
        case segments(asset, timeline, policy, cache.resource) do
          {:ok, segments, entries} ->
            cache =
              if entries do
                entries = {policy.assets[asset.id], entries}

                resource =
                  Map.update(
                    cache.resource,
                    :planned_edges,
                    %{asset.id => entries},
                    &Map.put(&1, asset.id, entries)
                  )

                %{cache | resource: resource}
              else
                cache
              end

            evaluate(asset, segments, policy, state_at, cache, timeline == [])

          {:infeasible, reason} ->
            {:ok, unknown(policy, reason), cache}
        end
    end
  catch
    {:resource_evaluation_failed, reason, failed_cache} -> {:error, reason, failed_cache}
  end

  def finish(_assets, _activities, %{resources: nil}, _state_at, cache), do: {:ok, :null, cache}

  def finish(assets, activities, policy, state_at, cache) do
    timelines = Enum.group_by(activities, & &1["asset_id"])

    rows =
      for {id, asset} <- Enum.sort(assets) do
        {id, asset, Enum.sort_by(Map.get(timelines, id, []), & &1["starts_at_s"])}
      end

    rows
    |> Replay.stream(policy, state_at, cache, &idle_report/4, &assess/5)
    |> Enum.reduce_while({:ok, %{}, cache}, fn {{id, asset, timeline}, proof},
                                               {:ok, reports, cache} ->
      case settle(asset, timeline, policy, state_at, cache, proof) do
        {:ok, report, cache} ->
          report =
            Map.update(
              report,
              "models",
              [],
              &Orbital.MissionAnalysis.ReportData.complete/1
            )

          report =
            Budget.time_stage("resource_retention", fn ->
              Orbital.MissionAnalysis.VerificationEvidence.retain(
                cache,
                "resource_feasibility",
                id,
                report
              )
            end)

          {:cont, {:ok, Map.put(reports, id, report), cache}}

        {:screened, witness, _cache} ->
          {:halt, {:error, {:energy_screen, witness}}}

        {:error, reason, _cache} ->
          {:halt, {:error, reason}}
      end
    end)
    |> case do
      {:ok, reports, cache} ->
        {:ok,
         %{
           "status" => status(Enum.map(reports, fn {_, r} -> r["status"] end)),
           "model_evaluation_count" => cache.resource.evaluations,
           "assets" => reports,
           "limits" =>
             if(cache[:idle_battery_source],
               do:
                 "Declared models with sampled replay or explicit idle reserve bounds. Telemetry and hardware validation remain outside scope.",
               else:
                 "Declared models and tested integration cadences only; no continuous certification, telemetry or hardware validation."
             )
         }, cache}

      error ->
        error
    end
  end

  defp settle(_, _, _, _, cache, {:booked, {status, result}, attitude, resource}) do
    Budget.settle_replay!(attitude + resource)
    cache = %{cache | evaluations: cache.evaluations + attitude}
    cache = update_in(cache.resource.evaluations, &(&1 + resource))
    {status, result, cache}
  end

  defp settle(asset, timeline, policy, state_at, cache, proof),
    do: assess(asset, timeline, policy, state_at, cache, proof)

  # Only a successful single-model certificate may bypass serial replay.
  # Preparation executes no model steps and cannot debit an unconsumed asset.
  defp idle_report(asset, policy, sample, cache) do
    with {:ok, segments, _} <- segments(asset, [], policy, cache.resource) do
      {[model], cache} =
        Budget.time_stage("resource_boundary_search", fn ->
          search_boundaries(asset, policy, sample, cache)
        end)

      grids = sample_grids(segments, model.boundaries, policy)

      proof =
        Orbital.MissionAnalysis.Screening.reserve_certificate(
          model,
          asset,
          segments,
          grids,
          policy,
          sample,
          cache
        )

      if proof, do: %{"status" => "supported", "models" => [certified_model(model, proof)]}
    else
      _ -> nil
    end
  catch
    {:resource_evaluation_failed, _, _} -> nil
  end

  def brief(report) do
    Map.update(report, "models", [], fn models ->
      Enum.map(models, fn m ->
        m =
          case m do
            %{"reserve_certificate" => %{"method" => "phase_energy_lower_bound"} = proof} ->
              Map.put(m, "reserve_certificate", Map.delete(proof, "phase_bounds"))

            _ ->
              m
          end

        Map.update!(m, "levels", fn levels -> Enum.map(levels, &Map.delete(&1, "samples")) end)
      end)
    end)
  end

  defp unknown(policy, reason),
    do: %{
      "status" => "unknown",
      "reason" => reason,
      "uncovered_intervals" => [
        %{
          "starts_at_s" => Orbital.Foundation.Epoch.to_seconds(policy.horizon.start),
          "ends_at_s" => Orbital.Foundation.Epoch.to_seconds(policy.horizon.stop),
          "reason" => reason
        }
      ]
    }

  # Keep one timeline per asset. An insertion may change the carried
  # momentum even on an edge whose neighbouring requests did not change.
  defp acquisition(source, activity, limits, nil, nil) do
    {Timeline.acquire(source, activity, limits), nil}
  end

  defp acquisition(source, activity, limits, previous, entries) do
    key = {source, activity["request_id"], hd(activity["attitude_profile"])}

    case previous do
      %{^key => plan} ->
        Budget.count_stage("keep_out_reused_edges")
        {{:ok, plan}, Map.put(entries, key, plan)}

      _ ->
        case Timeline.acquire(source, activity, limits) do
          {:ok, plan} = result -> {result, Map.put(entries, key, plan)}
          other -> {other, entries}
        end
    end
  end

  defp segments(asset, timeline, policy, runtime) do
    limits = policy.assets[asset.id]

    previous =
      if limits[:detour_reuse] do
        case get_in(runtime, [:planned_edges, asset.id]) do
          {^limits, entries} -> entries
          _ -> %{}
        end
      end

    result =
      Enum.reduce_while(
        timeline,
        {:ok, [], Timeline.initial(limits.initial), if(previous, do: %{})},
        fn a, {:ok, segments, source, entries} ->
          {acquired, entries} = acquisition(source, a, limits, previous, entries)

          case acquired do
            {:ok, plan} ->
              request = runtime.requests[a["request_id"]]
              config = policy.assets[asset.id].pointing_configurations[request.model]

              session = runtime.sessions[{asset.id, request.id}]
              law = request.model.pointing_law(session, config)

              profile =
                Orbital.Attitude.Profile.law(
                  a["starts_at_s"],
                  a["ends_at_s"],
                  law,
                  request.id,
                  policy.derivative_step_s
                )

              segment = %{
                start: a["starts_at_s"],
                stop: a["ends_at_s"],
                phase: "activity",
                scope: "activity:#{request.id}",
                replay_identity: {:activity, request.id, law},
                mode:
                  mode(
                    policy,
                    asset.id,
                    get_in(policy.path_constraints.assets, [asset.id, :activity_modes, request.id])
                  ),
                activity_type: request.activity_type,
                profile: profile,
                binding: {request, session, config, policy}
              }

              {:cont,
               {:ok,
                segments ++
                  motion_segments(
                    asset,
                    plan,
                    policy,
                    "transition",
                    mode(
                      policy,
                      asset.id,
                      get_in(policy.path_constraints.assets, [asset.id, :transition_mode])
                    )
                  ) ++ [segment], Timeline.finish(plan, a, policy, asset.id), entries}}

            {:infeasible, _} ->
              {:halt, {:infeasible, "resource_timeline_transition_infeasible"}}
          end
        end
      )

    case result do
      {:ok, segments, source, entries} ->
        case Horizon.transition(asset, source, policy) do
          {:ok, plan} ->
            {:ok,
             segments ++
               motion_segments(
                 asset,
                 plan,
                 policy,
                 "terminal",
                 mode(policy, asset.id, policy.horizon.terminals[asset.id].mode)
               ), entries}

          {:infeasible, _} ->
            {:infeasible, "resource_terminal_path_unavailable"}
        end

      other ->
        other
    end
  end

  defp mode(policy, id, name) do
    case get_in(policy.path_constraints.assets, [id, :modes, name]) do
      nil -> nil
      parameters -> %{"name" => name, "parameters" => parameters}
    end
  end

  defp motion_segments(asset, plan, policy, scope, default_mode) do
    origin = plan["source_epoch_s"]
    profile = Orbital.Attitude.Profile.motion(plan)

    segments =
      for p <- plan["phases"], p["ends_after_s"] > p["starts_after_s"] do
        %{
          start: max(origin, min(plan["destination_epoch_s"], origin + p["starts_after_s"])),
          stop: max(origin, min(plan["destination_epoch_s"], origin + p["ends_after_s"])),
          phase: p["kind"],
          replay_identity: {:motion, origin, p, plan["phases"]},
          scope: scope,
          mode:
            if(p["mode_name"], do: mode(policy, asset.id, p["mode_name"]), else: default_mode),
          activity_type: nil,
          profile: profile
        }
      end

    case segments do
      [] ->
        []

      segments ->
        segments
        |> List.update_at(0, &%{&1 | start: origin})
        |> List.update_at(-1, &%{&1 | stop: plan["destination_epoch_s"]})
        |> Enum.filter(&(&1.stop > &1.start))
    end
  end

  defp evaluate(asset, segments, policy, state_at, cache, idle?) do
    cache = cache |> Map.delete(:resource_mesh) |> Map.put(:resource_state_at, state_at)

    {models, cache} =
      Budget.time_stage("resource_boundary_search", fn ->
        search_boundaries(asset, policy, state_at, cache)
      end)

    boundaries = Enum.flat_map(models, & &1.boundaries)

    cache =
      cond do
        policy.resources.compact_replay and ReplayCache.active?() ->
          Map.put(cache, :resource_mesh, {segments, boundaries})

        not idle? && policy.resources.compact_replay && cache[:battery_checkpoints] ->
          Map.put(cache, :resource_mesh, {:append, segments, boundaries})

        true ->
          cache
      end

    {proof, cache} =
      route_proof(asset, models, segments, boundaries, policy, state_at, cache, idle?)

    if proof do
      [model] = models
      Budget.count_stage("phase_energy_certificates")

      row = %{
        "id" => model.id,
        "status" => "supported",
        "levels" => [],
        "reserve_certificate" => proof,
        "resolution_status" => "certified_by_energy_bound"
      }

      cache = put_in(cache, [:proposal_bounds, asset.id, :ledger], proof)

      {:ok, %{"status" => "supported", "models" => [row]},
       cache |> charge() |> Map.delete(:resource_state_at)}
    else
      with {nil, cache} <-
             energy_screen(asset, models, segments, boundaries, policy, state_at, cache) do
        case sampled(asset, segments, boundaries, models, policy, state_at, cache, idle?) do
          {:ok, %{"status" => "supported"} = report, next} ->
            # Keep only the last accepted ledger. A rejected insertion cannot
            # overwrite it, and a sampled success supersedes an earlier bound.
            if get_in(next, [:proposal_bounds, asset.id]) do
              ledger = TerminalBound.ledger(report["models"])
              {:ok, report, put_in(next, [:proposal_bounds, asset.id, :ledger], ledger)}
            else
              {:ok, report, next}
            end

          other ->
            other
        end
      else
        {witness, cache} -> {:screened, witness, Map.delete(cache, :resource_state_at)}
      end
    end
  end

  # For fixed mode and generation inputs, adding the same increment and
  # clipping to [0, capacity] preserves order. A reserve breach starting
  # full therefore also occurs (or occurred earlier) on the real timeline.
  defp energy_screen(_, [%{session: %{generation_session: %{shadow: _}}}], _, _, _, _, cache),
    do: {nil, cache}

  defp energy_screen(
         _,
         [%{module: Battery, session: %{storage: :equivalent_circuit}}],
         _,
         _,
         _,
         _,
         %{energy_screen: true} = cache
       ) do
    Budget.count_stage("circuit_energy_screen_declined")
    {nil, cache}
  end

  defp energy_screen(
         _,
         [%{initial: %{"arrays" => _}}],
         _,
         _,
         _,
         _,
         %{energy_screen: true} = cache
       ) do
    Budget.count_stage("array_energy_screen_declined")
    {nil, cache}
  end

  defp energy_screen(
         asset,
         [%{module: Battery, session: %{storage: :energy}, boundary_status: :complete} = model],
         segments,
         boundaries,
         policy,
         state_at,
         %{energy_screen: true} = cache
       ) do
    with true <- model.session.known_parameters,
         true <- policy.resources.compact_replay and Battery.replay_deterministic?(model.session),
         true <- route_mesh?(segments, boundaries, policy, 0.0),
         %{start: start} <- Enum.find(Enum.reverse(segments), &(&1.phase == "activity")) do
      Budget.time_screen("energy_screen", fn ->
        step = Enum.max(policy.resources.sample_steps_s)
        config = model.session.configuration

        initial =
          if start - 3600 <= hd(segments).start,
            do: model.initial,
            else: Map.put(model.initial, "energy_wh", config["capacity_wh"])

        # Keep the original clock even when the cut lies inside a long hold.
        segments
        |> Stream.drop_while(&(&1.stop < start - 3600))
        |> Stream.flat_map(&segment_intervals(&1, boundaries, step))
        |> Stream.drop_while(fn {_, a, _} -> a < start - 3600 end)
        |> Stream.take_while(fn {_, a, _} -> a <= start + 3600 end)
        |> Stream.take(2048)
        |> Enum.reduce_while({nil, initial, cache}, fn {s, a, b}, {_, state, ctx} ->
          with {:ok, sample, ctx} <- input(asset, s, a + (b - a) / 2, state_at, ctx) do
            sample = Map.merge(sample, %{interval_start_s: a, interval_end_s: b})
            {next, result, ctx} = call(model, state, sample, b - a, ctx)

            cond do
              Result.status(result) == "unknown" ->
                {:halt, {nil, state, ctx}}

              next["energy_wh"] < config["reserve_wh"] ->
                witness = %{
                  "scope" => "resources",
                  "rule_id" => "battery_reserve",
                  "phase" => s.phase,
                  "mode" => s.mode["name"],
                  "epoch_s" => b,
                  "sample_step_s" => step,
                  "upper_energy_wh" => next["energy_wh"],
                  "reserve_wh" => config["reserve_wh"],
                  "load_w" => result.metrics["load_w"]
                }

                {:halt, {witness, next, ctx}}

              true ->
                {:cont, {nil, next, ctx}}
            end
          else
            {_, _, ctx} -> {:halt, {nil, state, ctx}}
          end
        end)
        |> then(fn {witness, _, ctx} -> {witness, ctx} end)
      end)
    else
      _ -> {nil, cache}
    end
  end

  defp energy_screen(_, _, _, _, _, _, cache), do: {nil, cache}

  defp route_proof(_, [%{session: %{generation_session: %{shadow: _}}}], _, _, _, _, cache, _),
    do: {nil, cache}

  defp route_proof(
         _,
         [
           %{
             module: Battery,
             session: %{generation_session: %{electrical: %{bound_peak: peak}} = solar}
           }
         ],
         _,
         _,
         _,
         _,
         %{proposal_bounds: _} = cache,
         false
       )
       when peak == :unknown or is_map_key(solar, :drives) do
    Budget.count_stage("electrical_route_declined")
    {nil, cache}
  end

  defp route_proof(
         _,
         [%{module: Battery, session: %{storage: :equivalent_circuit}}],
         _,
         _,
         _,
         _,
         %{proposal_bounds: _} = cache,
         false
       ) do
    Budget.count_stage("circuit_route_declined")
    {nil, cache}
  end

  defp route_proof(
         asset,
         [
           %{
             module: Orbital.MissionAnalysis.Resource.Battery,
             session: %{storage: :energy},
             boundary_status: :complete
           } = model
         ],
         segments,
         boundaries,
         policy,
         state_at,
         %{proposal_bounds: bounds} = cache,
         false
       ) do
    with %{energy: %{} = energy} <- bounds[asset.id],
         true <- route_mesh?(segments, boundaries, policy, energy.guard),
         result <-
           Budget.time_stage("phase_energy_bound", fn ->
             Orbital.MissionAnalysis.Screening.reserve_certificate(
               model,
               asset,
               segments,
               {:route, energy},
               policy,
               state_at,
               cache
             )
           end),
         {proof, cache} when is_map(proof) <-
           refine_route(result, asset, model, segments, boundaries, policy, state_at, cache) do
      # A zero generation credit is not a proof that activity pointing exists.
      # Check exactly the midpoints used by the sampled model, including newly
      # introduced activities. A miss always takes the ordinary replay path.
      activities = Enum.filter(segments, &(&1.phase == "activity"))
      known = get_in(cache, [:activity_inputs, asset.id]) || MapSet.new()
      key = fn s -> {s.replay_identity, s.start, s.stop, policy.resources.sample_steps_s} end
      pending = Enum.reject(activities, &MapSet.member?(known, key.(&1)))

      intervals =
        Stream.flat_map(pending, fn segment ->
          Stream.flat_map(policy.resources.sample_steps_s, fn step ->
            segment_intervals(segment, boundaries, step)
          end)
        end)

      case Enum.reduce_while(intervals, {:ok, cache}, fn {s, a, b}, {:ok, ctx} ->
             case input(asset, s, a + (b - a) / 2, state_at, ctx) do
               {:ok, _, ctx} -> {:cont, {:ok, ctx}}
               {_, _, ctx} -> {:halt, {:fallback, ctx}}
             end
           end) do
        {:ok, ctx} ->
          inputs =
            Map.put(Map.get(ctx, :activity_inputs, %{}), asset.id, MapSet.new(activities, key))

          {proof, Map.put(ctx, :activity_inputs, inputs)}

        {:fallback, ctx} ->
          Budget.count_stage("phase_energy_fallbacks")
          {nil, ctx}
      end
    else
      {nil, next} ->
        Budget.count_stage("phase_energy_fallbacks")
        {nil, next}

      _ ->
        Budget.count_stage("phase_energy_fallbacks")
        {nil, cache}
    end
  end

  defp route_proof(_, _, _, _, _, _, cache, _), do: {nil, cache}

  # Restrict refinement to short phases. Longer holds retain the analytical
  # floor. Cache only the current draft's exact phase clocks for each asset.
  defp refine_route(
         {:refine, finish},
         asset,
         model,
         segments,
         boundaries,
         policy,
         state_at,
         cache
       ) do
    Budget.time_stage("local_battery_replay", fn ->
      steps = policy.resources.sample_steps_s
      known = get_in(cache, [:phase_transfers, asset.id]) || %{}
      certified = get_in(cache, [:proposal_bounds, asset.id, :energy, :solar_batch])
      batch = PhaseTransfer.prepare(model.session, certified)
      source = {asset, model.session, state_at, boundaries, batch}

      {transfers, {next, cache}} =
        BatteryCache.transfers(
          segments,
          steps,
          boundaries,
          @local_replay_limit_s,
          known,
          cache,
          &sample_transfer(&1, &2, source, &3)
        )

      tables = Map.put(Map.get(cache, :phase_transfers, %{}), asset.id, next)
      {finish.(transfers), Map.put(cache, :phase_transfers, tables)}
    end)
  end

  defp refine_route(proof, _, _, _, _, _, _, cache), do: {proof, cache}

  defp sample_transfer(segment, step, {asset, session, state_at, boundaries, batch}, cache) do
    intervals = segment_intervals(segment, boundaries, step)
    fetch = &input(asset, segment, &1, state_at, &2)
    PhaseTransfer.run(intervals, segment, session, batch, cache, fetch, &charge/1)
  end

  # Allow an extra uniform tick for floating-point rounding, plus one
  # per mandatory interior edge. SampleMesh omits a tick too close to an edge
  # for a midpoint. Check the mandatory edges themselves without walking the day.
  defp route_mesh?(segments, boundaries, policy, guard) do
    step = Enum.min(policy.resources.sample_steps_s)
    first = Orbital.Foundation.Epoch.to_seconds(policy.horizon.start)
    last = Orbital.Foundation.Epoch.to_seconds(policy.horizon.stop)
    edges = Enum.sort(boundaries) |> Enum.dedup_by(&(&1 * 1.0))
    limit = policy.resources.max_intervals_per_asset

    step > 4 * guard and policy.resources.compact_replay and
      Enum.reduce_while(segments, {first, 0}, fn s, {prev, n} ->
        critical = [s.start] ++ Enum.filter(edges, &(&1 > s.start and &1 < s.stop)) ++ [s.stop]
        count = n + ceil((s.stop - s.start) / step) + length(critical) - 1

        if s.start == prev and count <= limit and
             Enum.all?(Enum.chunk_every(critical, 2, 1, :discard), fn [a, b] ->
               mid = a + (b - a) / 2
               a < mid and mid < b
             end), do: {:cont, {s.stop, count}}, else: {:halt, :unknown}
      end)
      |> case do
        {t, _} -> t == last
        _ -> false
      end
  end

  defp certified_model(model, proof) do
    %{
      "id" => model.id,
      "status" => "supported",
      "assumptions" => model.assumptions,
      "reserve_certificate" => proof,
      "levels" => [],
      "resolution_status" =>
        if(proof["method"] == "zero_downlink_idle_storage_bound",
          do: "certified_by_storage_bound",
          else: "certified_by_energy_bound"
        ),
      "state_comparison" => %{
        "status" => "bounded_only",
        "final_state_range" => :null,
        "minimum_state_range" => :null
      }
    }
  end

  defp sample_grids(segments, boundaries, policy, native \\ nil) do
    Budget.time_stage("resource_grid", fn ->
      Enum.map(policy.resources.sample_steps_s, fn step ->
        grid =
          if policy.resources.compact_replay do
            (native &&
               NativeGrid.build(
                 segments,
                 boundaries,
                 step,
                 policy.resources.max_intervals_per_asset
               )) ||
              compact_intervals(
                segments,
                boundaries,
                step,
                policy.resources.max_intervals_per_asset
              )
          else
            intervals(segments, boundaries, step, policy.resources.max_intervals_per_asset)
          end

        {step, grid}
      end)
    end)
  end

  defp shadow_grids(shaded, asset, segments, boundaries, policy, state_at, cache, native) do
    sample = fn seg, t, ctx ->
      if ctx.resource.evaluations >= ctx.resource.policy.max_evaluations,
        do: throw({:shadow_search, ctx})

      case input(asset, seg, t, state_at, charge(ctx)) do
        {:ok, i, ctx} -> {i, ctx}
        {_, _, ctx} -> throw({:shadow_search, ctx})
      end
    end

    {fixed, moving} = Enum.split_with(shaded, fn {_, s, _} -> not is_map_key(s, :drives) end)

    search = fn models, parents, cache ->
      Enum.map_reduce(models, cache, fn {id, solar, batch}, ctx ->
        if solar.scene == nil, do: throw({:shadow_search, ctx})

        {events, plans, ctx} =
          Budget.time_stage("shadow_search", fn ->
            Orbital.MissionAnalysis.Resource.Generation.SolarArray.Shadow.Search.run(
              solar,
              parents,
              sample,
              ctx,
              batch
            )
          end)

        {{id, events, plans}, ctx}
      end)
    end

    {static, cache} = search.(fixed, Enum.map(segments, &{&1, &1.start, &1.stop}), cache)

    Enum.map_reduce(policy.resources.sample_steps_s, cache, fn step, ctx ->
      {dynamic, ctx} =
        if moving == [] do
          {[], ctx}
        else
          case compact_intervals(
                 segments,
                 boundaries,
                 step,
                 policy.resources.max_intervals_per_asset
               ) do
            {:ok, parents} -> search.(moving, parents, ctx)
            _ -> throw({:shadow_search, ctx})
          end
        end

      results = static ++ dynamic
      edges = for {_, events, _} <- results, event <- events, do: event["epoch_s"]
      splits = Enum.sort(Enum.uniq(boundaries ++ edges))
      single = put_in(policy.resources.sample_steps_s, [step])
      [{_, grid}] = sample_grids(segments, splits, single, native)
      {{step, {:shadow, grid, results}}, ctx}
    end)
  catch
    {:shadow_search, ctx} ->
      {Enum.map(
         policy.resources.sample_steps_s,
         &{&1, {:unknown, "structural_shadow_search_incomplete"}}
       ), ctx}
  end

  @doc false
  def sampled(asset, segments, boundaries, models, policy, state_at, cache, idle?) do
    shaded =
      for %{id: id, session: %{generation_session: %{shadow: _} = solar}} <- models,
          do: {id, solar}

    models = ThermalNetwork.pair(models)
    {models, native} = Strategy.prepare(models, asset, policy, state_at, cache, idle?)
    models = TerminalBound.prepare(models, asset, segments, policy, state_at, cache, idle?)

    shaded =
      for {id, solar} <- shaded do
        prepared = Enum.find(models, &(&1.id == id))
        battery = prepared && prepared.strategy.battery

        {id, solar, battery && battery.shadow_grid}
      end

    {grids, cache} =
      if shaded == [],
        do: {sample_grids(segments, boundaries, policy, native), cache},
        else: shadow_grids(shaded, asset, segments, boundaries, policy, state_at, cache, native)

    proofs =
      if shaded == [] and idle? and cache[:idle_battery_source] do
        {recorders, others} =
          Enum.split_with(models, &(&1.module == Orbital.MissionAnalysis.Resource.DataStorage))

        certify = fn model, ctx ->
          {model.id,
           Orbital.MissionAnalysis.Screening.reserve_certificate(
             model,
             asset,
             segments,
             grids,
             policy,
             state_at,
             ctx
           )}
        end

        proofs = Map.new(others, &certify.(&1, cache))

        covered =
          Enum.any?(others, fn model ->
            model.module == Orbital.MissionAnalysis.Resource.Battery and
              match?(%{"method" => "solar_lower_bound_idle_reserve"}, proofs[model.id])
          end)

        Map.merge(
          proofs,
          Map.new(recorders, &certify.(&1, Map.put(cache, :idle_energy_certified, covered)))
        )
      else
        %{}
      end

    {reports, cache} =
      Enum.map_reduce(models, cache, fn model, cache ->
        proof = proofs[model.id]

        if proof do
          {certified_model(model, proof), charge(cache)}
        else
          Budget.time_stage("resource_sampled_replay", fn ->
            Budget.time_stage("resource_" <> model.strategy.name, fn ->
              replay_model(model, asset, grids, policy, state_at, cache)
            end)
          end)
        end
      end)

    {:ok, %{"status" => status(Enum.map(reports, & &1["status"])), "models" => reports},
     Map.delete(cache, :resource_state_at)}
  end

  defp replay_model(model, asset, grids, policy, state_at, cache) do
    {levels, cache} =
      Enum.map_reduce(grids, cache, fn {step, grid}, cache ->
        grid =
          if model.boundary_status != :complete,
            do: {:unknown, :resource_contact_search_incomplete},
            else: grid

        case grid do
          {:shadow, {:unknown, reason}, _} ->
            {unknown_level(step, policy, reason), cache}

          {:shadow, {:ok, intervals}, results} ->
            id =
              case model.session do
                %{battery: %{id: id}} -> id
                _ -> model.id
              end

            {_, events, plans} = List.keyfind(results, id, 0, {id, [], []})
            model = put_in(model.strategy.reusable, false)

            model =
              if plans == [], do: model, else: Map.put(model, :shadow_plans, List.to_tuple(plans))

            {row, cache} = level(asset, model, intervals, step, policy, state_at, cache)
            {Map.put(row, "structural_contacts", events), cache}

          {:unknown, reason} ->
            {unknown_level(step, policy, reason), cache}

          {:ok, intervals} ->
            level(asset, model, intervals, step, policy, state_at, cache)
        end
      end)

    statuses = Enum.map(levels, & &1["status"])

    row = %{
      "id" => model.id,
      "status" => status(statuses),
      "assumptions" => model.assumptions,
      "state_comparison" => Orbital.MissionAnalysis.Resource.Comparison.summarize(levels),
      "resolution_status" =>
        if(length(Enum.uniq(statuses)) == 1,
          do: "agrees_across_tested_steps",
          else: "changes_across_tested_steps"
        ),
      "levels" => report_levels(levels)
    }

    row =
      if row["status"] == "supported" and
           Enum.any?(levels, &Map.has_key?(&1, "reserve_certificate")),
         do: Map.put(row, "resolution_status", "certified_by_terminal_bound"),
         else: row

    {row, cache}
  end

  defp model_search(
         %{
           module: Battery,
           session: %Battery.Session{
             generation_module: Orbital.MissionAnalysis.Resource.Generation.SolarArray,
             generation_session: %{shadow_model: "finite_sun"} = solar
           }
         } = model,
         asset,
         source,
         refinement
       ) do
    case Orbital.MissionAnalysis.Resource.Generation.SolarArray.solar_contacts(
           refinement,
           asset,
           solar,
           source
         ) do
      {:ok, _, _} = result ->
        Budget.count_stage("solar_contact_native")
        result

      :fallback ->
        Budget.count_stage("solar_contact_fallback")
        Battery.search_boundaries(model.session, source)
    end
  end

  defp model_search(model, _, source, _),
    do: model.module.search_boundaries(model.session, source)

  defp search_boundaries(asset, policy, state_at, cache) do
    refinement =
      case cache[:contact_source] || cache[:idle_battery_source] || cache[:path_source] do
        {^state_at, refinement} -> refinement
        _ -> nil
      end

    source =
      Orbital.Events.EventSearch.Source.new!(
        fn t -> state_at.(asset, t) end,
        policy.horizon.start,
        policy.horizon.stop,
        hd(asset.trajectory.states).frame,
        %{"evaluation" => "planning_runtime_state_sampler", "asset_id" => asset.id}
      )

    models = cache.resource.prepared[asset.id]

    Enum.map_reduce(models, cache, fn model, cache ->
      owner =
        if model.module == ThermalNetwork,
          do: ThermalNetwork.contact_model(model, models),
          else: model

      # Hashing the sampler function also hashes its captured fleet trajectories.
      # Compare sampler identity only among entries for this asset/model/horizon.
      key = {asset.id, owner.id, source.start, source.stop}
      searches = Map.get(cache, :resource_boundary_searches, %{})
      entries = Map.get(searches, key, [])

      {result, cache} =
        case Enum.find(entries, fn {sampler, _} -> sampler === state_at end) do
          {^state_at, result} ->
            {result, cache}

          nil ->
            result =
              if function_exported?(owner.module, :search_boundaries, 2) do
                search = fn -> model_search(owner, asset, source, refinement) end

                if owner.module == Orbital.MissionAnalysis.Resource.Battery and
                     Model.reusable?(owner),
                   do: ReplayCache.prepare({:boundaries, key}, search),
                   else: search.()
              else
                {:ok, [], :null}
              end

            searches = Map.put(searches, key, [{state_at, result} | entries])
            {result, Map.put(cache, :resource_boundary_searches, searches)}
        end

      case result do
        {:ok, boundaries, evidence} ->
          unless is_list(boundaries) and length(boundaries) <= 10000,
            do: raise(ArgumentError, "bounded resource contact list required")

          Enum.each(
            boundaries,
            &Arguments.number!(
              &1,
              "resource contact",
              Orbital.Foundation.Epoch.to_seconds(source.start),
              Orbital.Foundation.Epoch.to_seconds(source.stop)
            )
          )

          assumptions =
            Map.put(
              model.assumptions,
              "contact_search",
              JsonSafety.normalize_input!(evidence, "resource contact search")
            )

          {Map.merge(model, %{
             boundaries: model.boundaries ++ boundaries,
             boundary_status: :complete,
             assumptions: assumptions
           }), cache}

        {:error, reason} ->
          throw({:resource_evaluation_failed, reason, cache})

        {:unknown, evidence} ->
          # Unknown geometry/budget exhaustion cannot be silently integrated as sunlight.
          assumptions =
            Map.put(model.assumptions, "contact_search", %{
              "status" => "unknown",
              "evidence" =>
                if(is_map(evidence),
                  do: JsonSafety.normalize_input!(evidence, "incomplete resource contact search"),
                  else: inspect(evidence, limit: 20)
                )
            })

          {Map.merge(model, %{boundary_status: :unknown, assumptions: assumptions}), cache}

        _ ->
          raise ArgumentError, "invalid resource contact search result"
      end
    end)
  end

  defp compact_intervals(segments, boundaries, step, limit) do
    intervals = Stream.flat_map(segments, &segment_intervals(&1, boundaries, step))

    if Enum.any?(segments, &(ceil((&1.stop - &1.start) / step) > limit)) or
         intervals |> Stream.take(limit + 1) |> Enum.count() > limit,
       do: {:unknown, "resource_interval_limit_exceeded"},
       else: {:ok, intervals}
  end

  defp segment_intervals(segment, boundaries, step) do
    Orbital.MissionAnalysis.Support.SampleMesh.epochs(
      segment.start,
      segment.stop,
      step,
      boundaries,
      :resource
    )
    |> Stream.chunk_every(2, 1, :discard)
    |> Stream.map(fn [a, b] -> {segment, a, b} end)
  end

  # Appending replaces the entire terminal maneuver. Save only the prefix
  # through the last activity, one compact accumulator per cadence. No closure
  # crosses the cut, and the next segment starts on its own original grid.
  defp append_level(asset, model, segments, boundaries, step, initial, cache, fold) do
    last = length(segments) - Enum.find_index(Enum.reverse(segments), &(&1.phase == "activity"))

    prefix = &BatteryCache.prefix(asset, model, segments, boundaries, step, &1)

    {n, acc} =
      case get_in(cache, [:resource_prefix, {model.id, step}]) do
        {n, identity, saved} when n <= last ->
          # Exact equality distinguishes integer epochs, floats and signed zero.
          if prefix.(n) === identity do
            Budget.count_stage(model.strategy.name <> "_prefix_hits")
            Budget.count_stage(model.strategy.name <> "_intervals_reused", saved.propagated)
            {n, saved}
          else
            {0, initial}
          end

        _ ->
          {0, initial}
      end

    segments
    |> Enum.drop(n)
    |> Enum.with_index(n + 1)
    |> Enum.reduce_while({acc, cache}, fn {segment, index}, {acc, ctx} ->
      {next, ctx} = fold.(segment, boundaries, index == 1, {acc, ctx})

      cond do
        next.uncovered != [] or next.last != segment.stop ->
          {:halt, {next, ctx}}

        index == last and next.first_issue == :null ->
          labels =
            Map.put(
              Map.get(ctx, :resource_prefix, %{}),
              {model.id, step},
              {index, prefix.(index), next}
            )

          {:cont, {next, Map.put(ctx, :resource_prefix, labels)}}

        true ->
          {:cont, {next, ctx}}
      end
    end)
  end

  # A checkpoint includes all prefix evidence as well as the full model state.
  # Parent digests prevent using a checkpoint after any change to its prefix.
  defp checkpoint_levels(asset, model, segments, boundaries, step, initial, cache, fold) do
    root =
      ReplayCache.digest({asset.id, model.id, BatteryCache.identity(model), step, boundaries})

    {acc, cache, _} =
      Enum.reduce_while(segments, {initial, cache, root}, fn segment, {acc, cache, parent} ->
        key = ReplayCache.digest({parent, Map.drop(segment, [:binding, :profile])})

        case ReplayCache.fetch("resource_prefix", key) do
          {:ok, saved} ->
            {:cont, {saved, cache, key}}

          :error ->
            {next, cache} = fold.(segment, boundaries, parent == root, {acc, cache})

            if next.uncovered == [] and next.last == segment.stop do
              ReplayCache.store("resource_prefix", key, next)
              {:cont, {next, cache, key}}
            else
              {:halt, {next, cache, key}}
            end
        end
      end)

    {acc, cache}
  end

  defp intervals(segments, boundaries, step, limit) do
    Enum.reduce_while(segments, {:ok, []}, fn segment, {:ok, all} ->
      count = ceil((segment.stop - segment.start) / step)

      if count > limit do
        {:halt, {:unknown, "resource_interval_limit_exceeded"}}
      else
        critical = [
          segment.start,
          segment.stop | Enum.filter(boundaries, &(&1 > segment.start and &1 < segment.stop))
        ]

        # Uniform ticks a floating-point neighbour from a mandatory boundary can
        # create a fictitious interval with no representable midpoint. Retain the
        # exact boundary and omit only that redundant uniform tick. Distinct
        # mandatory boundaries still fail unknown if they cannot be resolved.
        ticks =
          for i <- 1..max(1, count),
              t = segment.start + i * step,
              t < segment.stop,
              Enum.all?(critical, fn edge ->
                lo = min(t, edge)
                hi = max(t, edge)
                mid = lo + (hi - lo) / 2
                t == edge or (mid > lo and mid < hi)
              end),
              do: t

        times = critical ++ ticks

        intervals =
          times
          |> Enum.sort()
          |> Enum.dedup_by(&(&1 * 1.0))
          |> Enum.chunk_every(2, 1, :discard)
          |> Enum.map(fn [a, b] -> {segment, a, b} end)

        if length(all) + length(intervals) > limit,
          do: {:halt, {:unknown, "resource_interval_limit_exceeded"}},
          else: {:cont, {:ok, all ++ intervals}}
      end
    end)
  end

  defp parent(plans, _, i, i), do: elem(plans, i)

  defp parent(plans, t, i, j) do
    m = div(i + j, 2)
    if t < elem(elem(plans, m), 1), do: parent(plans, t, i, m), else: parent(plans, t, m + 1, j)
  end

  defp level(asset, model, intervals, step, policy, state_at, cache) do
    start = Orbital.Foundation.Epoch.to_seconds(policy.horizon.start)
    stop = Orbital.Foundation.Epoch.to_seconds(policy.horizon.stop)

    initial = %{
      state: model.initial,
      samples: [],
      statuses: [],
      propagated: 0,
      first_issue: :null,
      extrema: extrema(%{}, model.initial),
      margins: %{},
      last: start,
      steady: nil,
      stationary: false,
      uncovered: []
    }

    compact = policy.resources.compact_replay

    reuse_recorder = model.strategy.steady

    advance = fn {segment, a, b}, {acc, cache}, prepared ->
      midpoint = a + (b - a) / 2

      cond do
        b > a and (midpoint <= a or midpoint >= b) ->
          {:halt, {halt_unknown(acc, a, stop, "resource_epoch_resolution_insufficient"), cache}}

        a != acc.last ->
          {:halt, {halt_unknown(acc, acc.last, stop, "resource_timeline_gap_or_overlap"), cache}}

        true ->
          # In a single recorder session with no contacts, epoch cannot
          # change the rate. Mode and phase fix all flows independently of
          # battery and pointing. Equal duration and unchanged state repeat
          # the same checks and extrema. Keep every grid edge and charge.
          key = if reuse_recorder, do: {segment.mode, segment.phase, b - a}

          repeat = reuse_recorder and key === acc.steady and b > a

          input =
            if repeat and acc.stationary do
              {:ok, nil, cache}
            else
              model_input(model, asset, segment, a, b, midpoint, state_at, cache)
            end

          case input do
            {:ok, _, cache} when repeat ->
              {:cont, {%{acc | last: b, propagated: acc.propagated + 1}, charge(cache)}}

            {:ok, input, cache} ->
              input =
                Map.merge(input, %{
                  interval_start_s: a,
                  interval_end_s: b,
                  segment_start_s: segment.start
                })

              input =
                if not compact and
                     (match?(%{generation_session: %{electrical: _}}, model.session) or
                        match?(
                          %{battery: %{session: %{generation_session: %{electrical: _}}}},
                          model.session
                        )), do: Map.put(input, :full_resource_evidence, true), else: input

              input =
                if is_map_key(model, :shadow_plans) and b > a do
                  {origin, _, plans} =
                    parent(model.shadow_plans, midpoint, 0, tuple_size(model.shadow_plans) - 1)

                  Map.put(input, :shadow_parent, {origin, plans})
                else
                  input
                end

              # The binding returns checked numeric columns with fixed check IDs and units.
              # Only callback results need general-purpose shape validation.
              {next, result, cache} =
                case segment do
                  %{recorder_row: row} when model.module == DataStorage ->
                    cache = charge(cache)

                    {:ok, next, result} =
                      DataStorage.decode(acc.state, segment.mode, model.session, row)

                    {next, result, cache}

                  _ when model.module == Battery and not is_nil(prepared) ->
                    cache = charge(cache)
                    {next, result} = Battery.Batch.result(prepared, acc.state, model.session)
                    # The internal adapter fixes the ordered IDs and units.
                    # Retain the callback margin and detail admission rules.
                    Enum.each(
                      result.checks,
                      &Orbital.MissionAnalysis.Path.CheckResult.validate_values!/1
                    )

                    {next, result, cache}

                  _ ->
                    call(model, acc.state, input, b - a, cache, prepared)
                end

              status = Result.status(result)

              evidence = %{
                "starts_at_s" => a,
                "ends_at_s" => b,
                "evaluated_at_s" => midpoint,
                "scope" => segment.scope,
                "phase" => segment.phase,
                "mode" => segment.mode,
                "checks" => result.checks,
                "metrics" =>
                  Orbital.MissionAnalysis.ReportData.pending(
                    result.metrics,
                    "resource metrics"
                  )
              }

              if status == "violated" and acc.first_issue == :null and is_map_key(next, "soc") do
                for check <- result.checks, check.status == :violated do
                  reason = (check.details || %{})["reason"]

                  Budget.count_stage(
                    Enum.join(["circuit_violation", segment.mode["name"], check.id, reason], "_")
                  )
                end
              end

              issue =
                cond do
                  status == "supported" or acc.first_issue != :null ->
                    acc.first_issue

                  compact and is_map_key(next, "bus") and is_number(result.metrics["shed_wh"]) and
                      result.metrics["shed_wh"] > 0 ->
                    Battery.Bus.issue(
                      segment,
                      a,
                      b,
                      result.checks,
                      result.metrics["shed_by_group_wh"]
                    )

                  true ->
                    evidence
                end

              acc = %{
                acc
                | statuses: Enum.uniq([status | acc.statuses]),
                  first_issue: issue,
                  margins: margins(acc.margins, result.checks)
              }

              if Enum.any?(result.checks, &(&1.status == :unknown)) do
                {:halt, {halt_unknown(acc, a, stop, "resource_model_unknown"), cache}}
              else
                sample =
                  Map.merge(evidence, %{
                    "epoch_s" => b,
                    "state" => Orbital.MissionAnalysis.ReportData.pending(next, "resource state")
                  })

                sample =
                  if Map.has_key?(input, :kinematics_start),
                    do:
                      Map.put(sample, "kinematics", %{
                        "start" =>
                          Map.take(
                            input.kinematics_start,
                            ~w(epoch_s quaternion_wxyz angular_velocity_inertial_deg_s angular_acceleration_inertial_deg_s2)
                          ),
                        "mid" =>
                          Map.take(
                            input.kinematics_mid,
                            ~w(epoch_s quaternion_wxyz angular_velocity_inertial_deg_s angular_acceleration_inertial_deg_s2)
                          ),
                        "end" =>
                          Map.take(
                            input.kinematics_end,
                            ~w(epoch_s quaternion_wxyz angular_velocity_inertial_deg_s angular_acceleration_inertial_deg_s2)
                          )
                      }),
                    else: sample

                {:cont,
                 {%{
                    acc
                    | state: next,
                      steady: if(reuse_recorder and next === acc.state, do: key),
                      last: b,
                      samples: if(compact, do: [], else: [sample | acc.samples]),
                      propagated: acc.propagated + if(b > a, do: 1, else: 0),
                      extrema: extrema(acc.extrema, next)
                  }, cache}}
              end

            {:unknown, reason, cache} ->
              {:halt, {halt_unknown(acc, a, stop, inspect(reason)), cache}}

            {:error, reason, cache} ->
              throw({:resource_evaluation_failed, reason, cache})
          end
      end
    end

    batch_recorder =
      model.module == DataStorage and
        RecorderTimeline.eligible?(model.session, reuse_recorder, stop - start, step)

    reduce = fn rows, pair ->
      cond do
        batch_recorder -> RecorderTimeline.reduce(rows, model.session, pair, &advance.(&1, &2, nil))
        model.module == Battery -> Battery.Batch.reduce(rows, pair, model, advance)
        true -> Precompute.reduce(rows, pair, model, advance)
      end
    end

    fold = fn segment, boundaries, first, pair ->
      pair =
        if first,
          do: Precompute.reduce([{segment, start, start}], pair, model, advance),
          else: pair

      scalar = fn request, pair ->
        intervals = segment_intervals(segment, boundaries, step)

        {skip, intervals} =
          case request do
            {:one, offset} -> {offset, Stream.take(intervals, offset + 1)}
            offset -> {offset, intervals}
          end

        if skip == 0 do
          reduce.(intervals, pair)
        else
          # Recover the exact boundary term before resuming. An immediate
          # halt publishes the previous epoch, including its numeric type.
          intervals
          |> Stream.drop(skip)
          |> Enum.reduce_while(pair, fn {_, a, _} = interval, {acc, ctx} ->
            acc = if a == acc.last, do: %{acc | last: a}, else: acc
            advance.(interval, {acc, ctx}, nil)
          end)
        end
      end

      cond do
        elem(pair, 0).uncovered != [] ->
          pair

        match?(%{counts: _}, intervals) ->
          Strategy.advance(model.strategy, intervals, segment, pair, scalar)

        true ->
          scalar.(0, pair)
      end
    end

    plain = fn ->
      case intervals do
        %{segments: segments} ->
          segments
          |> Enum.with_index()
          |> Enum.reduce_while({initial, cache}, fn {segment, index}, pair ->
            {next, ctx} = fold.(segment, intervals.boundaries, index == 0, pair)

            if next.uncovered == [], do: {:cont, {next, ctx}}, else: {:halt, {next, ctx}}
          end)

        _ ->
          {segment, _, _} = Enum.at(intervals, 0)

          if batch_recorder or model.module == Battery do
            case advance.({segment, start, start}, {initial, cache}, nil) do
              {:halt, pair} -> pair
              {:cont, pair} -> reduce.(intervals, pair)
            end
          else
            evaluations = Stream.concat([{segment, start, start}], intervals)
            Precompute.reduce(evaluations, {initial, cache}, model, advance)
          end
      end
    end

    {acc, cache} =
      case cache[:resource_mesh] do
        {:append, segments, boundaries} when model.strategy.reusable ->
          append_level(asset, model, segments, boundaries, step, initial, cache, fold)

        {segments, boundaries} ->
          if model.strategy.reusable do
            checkpoint_levels(asset, model, segments, boundaries, step, initial, cache, fold)
          else
            plain.()
          end

        _ ->
          plain.()
      end

    acc =
      if acc.last < stop and acc.uncovered == [] and not is_map_key(acc, :tail_proof),
        do: halt_unknown(acc, acc.last, stop, "resource_timeline_incomplete"),
        else: acc

    {requested, width} =
      case intervals do
        %{requested: count, width: width} ->
          {count, width}

        _ ->
          {Enum.count(intervals),
           Enum.reduce(intervals, 0, fn {_, a, b}, width -> max(width, b - a) end)}
      end

    row = %{
      "sample_step_s" => step,
      "status" => status(acc.statuses),
      "initial_state" => model.initial,
      "samples" => Enum.reverse(acc.samples),
      "requested_interval_count" => requested,
      "propagated_interval_count" => acc.propagated,
      "maximum_requested_interval_s" => width,
      "state_extrema" => acc.extrema,
      "minimum_margins" => acc.margins,
      "first_issue" => acc.first_issue,
      "uncovered_intervals" => acc.uncovered,
      "evaluated_through_s" => acc.last,
      "final_state" => if(acc.uncovered == [], do: acc.state, else: :null)
    }

    if proof = acc[:tail_proof] do
      {row
       |> Map.drop(~w(state_extrema minimum_margins))
       |> Map.put("final_state", :null)
       |> Map.put("reserve_certificate", proof), cache}
    else
      {row, cache}
    end
  end

  defp orientation(
         asset,
         %{profile: %{law: law}, binding: {request, session, config, policy}},
         t,
         cache
       ) do
    Tracking.orientation_law(
      law,
      asset,
      request,
      session,
      t,
      config,
      policy,
      cache.resource_state_at,
      cache
    )
  end

  defp orientation(_, %{profile: profile}, t, cache),
    do: {:ok, Orbital.Attitude.Profile.at(profile, t).quaternion, cache}

  defp kinematics(
         asset,
         %{profile: %{law: law}, binding: {request, session, config, policy}},
         t,
         cache
       ) do
    Tracking.sample_law(
      law,
      asset,
      request,
      session,
      t,
      config,
      policy,
      cache.resource_state_at,
      cache
    )
  end

  defp kinematics(_, %{replay_identity: {:motion, origin, p, _}}, t, cache) do
    k = Motion.kinematics_at_phase(p, origin, t)

    {:ok,
     %{
       "epoch_s" => t,
       "quaternion_wxyz" => Tuple.to_list(k.quaternion),
       "angular_velocity_inertial_deg_s" => Tuple.to_list(k.angular_velocity_deg_s),
       "angular_acceleration_inertial_deg_s2" => Tuple.to_list(k.angular_acceleration_deg_s2)
     }, cache}
  end

  defp model_input(model, asset, segment, a, b, t, state_at, cache) do
    with {:ok, input, cache} <- input(asset, segment, t, state_at, cache) do
      if model.strategy.kinematics do
        with {:ok, first, cache} <- kinematics(asset, segment, a, cache),
             {:ok, mid, cache} <- kinematics(asset, segment, t, cache),
             {:ok, last, cache} <- kinematics(asset, segment, b, cache) do
          {:ok,
           Map.merge(input, %{
             kinematics_start: first,
             kinematics_mid: mid,
             kinematics_end: last,
             activity_type: segment.activity_type
           }), cache}
        end
      else
        {:ok, input, cache}
      end
    end
  end

  defp input(asset, segment, t, state_at, cache) do
    if segment.mode == nil do
      {:unknown, :resource_payload_mode_unknown, cache}
    else
      case state_at.(asset, t) do
        {:ok, state} ->
          case orientation(asset, segment, t, cache) do
            {:ok, q, cache} ->
              {:ok,
               %{
                 epoch_s: t,
                 spacecraft_state: state,
                 pointing: Pointing.new!(state.frame, q),
                 mode: segment.mode,
                 scope: segment.scope,
                 phase: segment.phase
               }, cache}

            other ->
              other
          end

        {:error, reason} ->
          {:error, reason, cache}
      end
    end
  end

  defp call(model, state, input, dt, cache, prepared \\ nil) do
    cache = charge(cache)

    cache =
      if model.module == ThermalNetwork and is_map_key(model.session, :battery),
        do: charge(cache),
        else: cache

    if model.module == ThermalNetwork do
      Budget.count_stage(
        cond do
          dt == 0 -> "thermal_initial"
          prepared != nil -> "thermal_batch_rows"
          true -> "thermal_scalar"
        end
      )

      if is_map_key(model.session, :drives), do: Budget.count_stage("thermal_linked_scalar")

      if dt > 0 and is_map_key(state, "soc") and
           state["soc"] < model.session.battery.session.circuit.reserve,
         do: Budget.count_stage("circuit_thermal_scalar_below_reserve")
    end

    result =
      if prepared,
        do: prepared.(state, input, dt),
        else: model.module.step(state, input, dt, model.session)

    case result do
      {:ok, next, %Result{} = result} ->
        {native_state!(next), Result.validate!(result), cache}

      {:error, reason} ->
        throw({:resource_evaluation_failed, reason, cache})

      _ ->
        raise ArgumentError, "invalid resource step result"
    end
  end

  defp charge(cache) do
    if cache.resource.evaluations >= cache.resource.policy.max_evaluations,
      do: throw({:resource_evaluation_failed, :resource_evaluation_budget_exhausted, cache})

    Orbital.MissionAnalysis.Budget.charge!("resource")
    update_in(cache.resource.evaluations, &(&1 + 1))
  end

  defp report_levels(levels) do
    Enum.map(levels, fn level ->
      Enum.reduce(["initial_state", "final_state"], level, fn field, report ->
        case Map.fetch(report, field) do
          {:ok, value} when is_map(value) ->
            Map.put(
              report,
              field,
              Orbital.MissionAnalysis.ReportData.pending(value, "resource state")
            )

          _ ->
            report
        end
      end)
    end)
  end

  defp native_state!(state) when is_map(state),
    do: Orbital.MissionAnalysis.NativeData.container!(state, "resource state")

  defp native_state!(_),
    do: raise(ArgumentError, "resource state must be native map or struct data")

  defp status(statuses) do
    cond do
      "violated" in statuses -> "violated"
      statuses == [] or "unknown" in statuses -> "unknown"
      true -> "supported"
    end
  end

  defp halt_unknown(acc, a, b, reason),
    do: %{
      acc
      | statuses: ["unknown" | acc.statuses],
        uncovered: [%{"starts_at_s" => a, "ends_at_s" => b, "reason" => reason}]
    }

  defp unknown_level(step, policy, reason),
    do: %{
      "sample_step_s" => step,
      "status" => "unknown",
      "samples" => [],
      "uncovered_intervals" => unknown(policy, reason)["uncovered_intervals"],
      "reason" => reason
    }

  defp extrema(acc, state) do
    Enum.reduce(Orbital.MissionAnalysis.NativeData.fields(state), acc, fn
      {key, x}, acc when is_number(x) ->
        Map.update(acc, key, %{"min" => x, "max" => x}, fn old ->
          %{"min" => min(old["min"], x), "max" => max(old["max"], x)}
        end)

      _, acc ->
        acc
    end)
  end

  defp margins(acc, checks) do
    Enum.reduce(checks, acc, fn c, acc ->
      if is_number(c.margin),
        do:
          Map.update(acc, c.id, %{"margin" => c.margin, "margin_unit" => c.margin_unit}, fn old ->
            if old["margin_unit"] != c.margin_unit,
              do: raise(ArgumentError, "resource check margin units changed during integration")

            %{old | "margin" => min(old["margin"], c.margin)}
          end),
        else: acc
    end)
  end
end
