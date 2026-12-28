defmodule Orbital.MissionAnalysis do
  @moduledoc """
  Opt-in mission-independent sampled opportunity analysis and scheduling.

  Models own physical feasibility and predicted outcomes. This runner owns
  request/asset identities, sampling integrity, opportunity grouping, static
  resource budgets, deterministic scheduling, and explanations. It accepts
  existing `Trajectory` values, independently of how they were generated.

  `include_samples: false` releases dense opportunity scan/model diagnostics only
  after all audits, retaining outcomes, unknown intervals, counters and first
  failed-check examples. Full diagnostics remain the default.

  With compact sampled diagnostics, `:screen_pairs` can exclude built-in surface
  searches whose possibly visible samples cannot span the service duration.
  Screened analyses record their reason and omit model evaluations.

  For sampled studies, set `:discovery_workers` to run independent asset chunks
  concurrently. Model and environment callbacks must support independent processes.
  Pass `:discovery_nodes` to distribute bounded chunks round-robin over BEAM
  nodes running the same code. With default options discovery runs in the caller.

  Reference trajectory refinement also supports local discovery workers. Each worker
  receives the integration anchors and visibility bounds for its spacecraft.
  Reports retain asset/request order, and physical scheduling reuses the model sessions.

  With a `:report_sink`, final opportunity and decision rows are published in
  order, and the result carries a `"report_stream"` descriptor. See
  `Orbital.MissionAnalysis.ReportStream` for the writer and reader contracts.

  All times are absolute seconds since J2000 in one explicitly declared scale.
  No frame/time transformation, propagation, command execution, or legacy
  campaign-artifact adaptation is implicit. Every request asks for one continuous
  activity; lifecycle adapters can carry explicit source-bound activity segments.
  """

  alias Orbital.Foundation.{Frame, StateVector}
  alias Orbital.MissionAnalysis.{Asset, Evaluation, Request, WindowRefinement}
  alias Orbital.Foundation.Arguments
  alias Orbital.MissionAnalysis.Attitude.Policy
  alias Orbital.MissionAnalysis.OpportunityPartitions.Frontier

  alias Orbital.MissionAnalysis.{
    Admission,
    Budget,
    DiscoveryBatch,
    OpportunityPartitions,
    PairScreen,
    Scheduling,
    Screening
  }

  alias Orbital.Artifact.JsonSafety

  @limits [
    "sampled feasibility only; constraints may fail between samples",
    "opportunities end at observed eligible samples; no extrapolation or root finding",
    "one asset and one continuous activity per fulfilled request",
    "deterministic value-first greedy scheduling; no global optimality claim",
    "declared non-replenishing resource budgets; no subsystem simulation",
    "declared asset separation; no initial-attitude acquisition or slew simulation",
    "no automatic repair, mission-plan import, approval, or execution authority"
  ]

  @doc "Analyzes model opportunities and builds an explainable analysis-only schedule."
  def run(assets, requests, context, opts) do
    case run_profiled(assets, requests, context, opts) do
      {:ok, report, _measurements} -> {:ok, report}
      error -> error
    end
  end

  @doc "Runs the same planner, returning monotonic wall times separately from deterministic evidence."
  def run_profiled(assets, requests, context, opts),
    do: run_profiled(assets, requests, context, opts, &Function.identity/1)

  @doc "Finalizes an adapter report before checking its external output size."
  def run_profiled(assets, requests, context, opts, finalize) when is_function(finalize, 1) do
    execute(assets, requests, context, opts, finalize, nil)
  end

  @doc false
  def replay_windows(assets, requests, context, opts, summaries) do
    execute(assets, requests, context, opts, &Function.identity/1, summaries)
  end

  defp execute(assets, requests, context, opts, finalize, replay) do
    if Keyword.keyword?(opts) do
      Orbital.MissionAnalysis.ReportStream.validate_options!(opts)

      admission =
        case opts[:admission] do
          nil -> nil
          value -> Admission.validate!(value)
        end

      OpportunityPartitions.with_directory(admission, opts[:shared_demand], fn directory ->
        Admission.with_output(admission, opts, fn options ->
          with {:ok, report, times} <-
                 Budget.with_admission(admission, fn ->
                   Orbital.MissionAnalysis.VerificationEvidence.run(
                     options[:verification_sink],
                     options[:scheduling] != nil,
                     fn capture ->
                       plan(assets, requests, context, options, capture, directory, replay)
                     end
                   )
                 end),
               do: finish_report(report, finalize, options[:report_sink], admission, times)
        end)
      end)
    else
      {:error, {:invalid_mission_analysis, "invalid mission analysis options"}}
    end
  rescue
    error in Admission.Rejection -> {:error, {:admission_rejected, error}}
    error in ArgumentError -> {:error, {:invalid_mission_analysis, Exception.message(error)}}
  end

  defp finish_report(raw, finalize, sink, admission, times) do
    {us, {report, bytes}} =
      :timer.tc(fn ->
        Orbital.MissionAnalysis.ReportStream.finish(raw, finalize, sink, admission)
      end)

    times =
      if bytes,
        do:
          Map.merge(times, %{
            "published_report_bytes" => bytes,
            "report_publication_ms" => us / 1000
          }),
        else: times

    {:ok, report, times}
  end

  alias Orbital.MissionAnalysis.Scheduling.SiteService

  defp plan(assets, requests, context, opts, capture, directory, replay) do
    try do
      {gap, separation, include_samples?, refinement, attitude, opportunity_search, scheduling} =
        options!(opts)

      typed = opts[:admission]
      compact = opts[:verification_sink] == :compact_replay

      shared = opts[:shared_demand]

      if shared != nil and not is_map(shared),
        do: raise(ArgumentError, "shared_demand must be a map")

      for key <- [:route_screens, :battery_checkpoints, :audit_screens, :coverage_screen],
          not is_boolean(Map.get(shared || %{}, key, false)),
          do: raise(ArgumentError, "#{key} must be boolean")

      additive = SiteService.validate!(requests, shared)

      shared =
        if shared && additive,
          do: Map.merge(shared, %{additive: true, admission: typed}),
          else: shared

      if is_map(shared) and Map.has_key?(shared, :mode) do
        unless (shared.mode == :bounded and compact and typed) && attitude && attitude.horizon &&
                 is_nil(scheduling) && opts[:discovery_sink] == :summary,
               do:
                 raise(
                   ArgumentError,
                   "bounded shared demand requires compact replay, typed admission, summary discovery and an attitude horizon"
                 )

        unless Map.has_key?(shared, :sites) and Map.has_key?(shared, :site_change_s),
          do: raise(ArgumentError, "bounded shared demand requires sites and site_change_s")
      end

      policies =
        if attitude,
          do: Enum.reject([attitude.resources, attitude.path_constraints], &is_nil/1),
          else: []

      if (compact and is_nil(typed)) or Enum.any?(policies, &(&1.compact_replay != compact)),
        do:
          raise(
            ArgumentError,
            "compact replay policies require typed admission and the compact replay sink"
          )

      if typed && (opts[:sparse_grid_budget] || opts[:discovery_workers]),
        do: raise(ArgumentError, "choose one admission configuration")

      workers = if typed, do: typed.workers, else: Keyword.get(opts, :discovery_workers, 1)

      unless is_integer(workers) and workers in 1..64,
        do: raise(ArgumentError, "discovery_workers must be in 1..64")

      nodes = Keyword.get(opts, :discovery_nodes, [node()])

      unless is_list(nodes) and nodes != [] and Enum.all?(nodes, &is_atom/1),
        do: raise(ArgumentError, "discovery_nodes must contain BEAM node names")

      portable? =
        opts[:discovery_sink] == :summary and not is_nil(refinement) and
          Screening.portable_discovery?(refinement)

      if refinement && (workers > 1 or nodes != [node()]) do
        unless (nodes == [node()] or portable?) and Screening.local_discovery?(refinement),
          do:
            raise(
              ArgumentError,
              "parallel refined discovery requires a local reference sampler"
            )
      end

      screen = Keyword.get(opts, :screen_pairs, false)

      unless is_boolean(screen) and (not screen or (not include_samples? and is_nil(refinement))),
        do: raise(ArgumentError, "screen_pairs requires compact sampled discovery")

      if is_list(assets) and is_nil(typed) and Enum.any?(assets, &is_struct(&1, Asset.Source)),
        do: raise(ArgumentError, "spacecraft sources require typed admission")

      validate_inputs!(assets, requests, attitude)

      contact =
        Scheduling.ContactPlan.validate!(
          opts[:contact_plan],
          assets,
          requests,
          attitude,
          scheduling
        )

      if contact && shared, do: raise(ArgumentError, "contact_plan cannot mix with shared demand")
      if shared, do: Scheduling.SharedDemand.request_map!(requests, shared.sites)
      attitude = Orbital.MissionAnalysis.Models.Loads.bind(attitude, assets, requests)
      samples = if is_nil(typed), do: Enum.sum(Enum.map(assets, &sample_count(&1, refinement)))

      sink = Keyword.get(opts, :discovery_sink)

      projected =
        if (typed || (sink == :summary and opts[:sparse_grid_budget])) && refinement,
          do: Screening.projected_selector(refinement, assets, requests, context)

      if typed,
        do:
          Admission.supported!(
            is_function(projected) and not include_samples? and not is_nil(opportunity_search) and
              (sink == :summary or is_function(sink, 1))
          )

      select =
        if sink != nil do
          unless (sink == :summary or is_function(sink, 1)) and not include_samples? and
                   not is_nil(refinement) and not is_nil(opportunity_search) and
                   (nodes == [node()] or portable?) and
                   Screening.local_discovery?(refinement),
                 do:
                   raise(ArgumentError, "discovery_sink requires compact local indexed discovery")

          projected || Screening.request_selector(refinement, assets, requests, context) ||
            raise ArgumentError, "discovery_sink requires a site index"
        end

      grid_budget = typed || opts[:sparse_grid_budget]

      # A summary stream can split an asset across workers without changing
      # the one-callback-per-asset contract of external evidence sinks.
      shard_limit = if typed, do: typed.batch_work, else: div(Admission.legacy_grid(), workers)

      batch_size =
        cond do
          sink != :summary or is_nil(grid_budget) or is_nil(select) ->
            nil

          typed ->
            {:grid, shard_limit}

          true ->
            mesh = Map.take(refinement, [:minimum_sample_count])
            fn asset -> max(1, div(shard_limit, grid_size(asset, mesh, opportunity_search))) end
        end

      if grid_budget != nil do
        unless typed ||
                 (select && Screening.valid_grid_budget?(grid_budget) &&
                    (is_integer(grid_budget) or is_function(projected))),
               do:
                 raise(
                   ArgumentError,
                   "sparse_grid_budget requires indexed streaming discovery and 1..100000000 grid samples"
                 )

        stored_samples =
          if is_nil(typed) and sink == :summary and refinement.time_blocks,
            do: Enum.sum(Enum.map(assets, &length(&1.trajectory.states))),
            else: samples

        if is_nil(typed) and stored_samples > Admission.legacy_grid(),
          do:
            raise(
              ArgumentError,
              "sparse discovery requires #{stored_samples} output samples; limit is 3000000"
            )
      else
        if samples * length(requests) > Admission.legacy_grid() do
          unless not include_samples? and opportunity_search != nil and refinement != nil and
                   samples <= Admission.legacy_grid() and
                   ((select &&
                       indexed_within_budget?(
                         assets,
                         select,
                         context,
                         refinement,
                         opportunity_search,
                         Admission.legacy_grid()
                       )) ||
                      Screening.within_budget?(
                        assets,
                        requests,
                        context,
                        refinement,
                        Admission.legacy_grid()
                      )),
                 do: raise(ArgumentError, "mission analysis exceeds 3000000 sample evaluations")
        end
      end

      filter = fn rows ->
        rows
        |> Scheduling.Availability.apply(
          if(scheduling, do: scheduling.availability),
          assets,
          requests,
          attitude
        )
        |> Scheduling.CommandDelivery.apply(
          if(scheduling, do: scheduling.command_delivery),
          assets,
          requests,
          attitude
        )
      end

      run = fn store ->
        with {opportunity_us, {:ok, reports, sessions, opportunities, sparse}} <-
               :timer.tc(fn ->
                 if select do
                   count_backends =
                     not is_nil(typed) and not is_nil(shared) and not is_map_key(shared, :mode)

                   analyze = fn asset, candidates, local, credit ->
                     Orbital.Astro.Environment.Provider.with_epoch_cache(context, fn ->
                       results =
                         if sink == :summary and opportunity_search != nil and
                              local.search_backend != :reference do
                           Orbital.MissionAnalysis.Screening.search_batch(
                             local,
                             asset,
                             candidates,
                             context,
                             opportunity_search
                           )
                         else
                           %{}
                         end

                       local = %{local | batch_results: results}

                       Orbital.MissionAnalysis.SparseDiscovery.analyze_batch(
                         asset,
                         candidates,
                         context,
                         sink,
                         credit,
                         batch_analyzer(
                           asset,
                           candidates,
                           context,
                           gap,
                           local,
                           opportunity_search
                         )
                       )
                       |> case do
                         {:ok, id, rows, sessions, us} when count_backends ->
                           {:ok, id, rows, sessions, us, map_size(results)}

                         other ->
                           other
                       end
                     end)
                   end

                   selection =
                     if grid_budget do
                       charge = fn asset, batch, local ->
                         candidate_work(asset, batch, local, context, opportunity_search)
                       end

                       selector = projected || fn asset, _local -> select.(asset) end
                       {:admit, selector, charge, grid_budget, shard_limit}
                     else
                       select
                     end

                   sparse_filter =
                     if scheduling && (scheduling.availability || scheduling.command_delivery),
                       do: filter,
                       else: :identity

                   schedule =
                     if match?(%{mode: :bounded}, opts[:shared_demand]) do
                       evaluate_asset = fn asset, windows, sessions, policy, local, shared ->
                         schedule_selected(
                           [asset],
                           requests,
                           windows,
                           sessions,
                           policy,
                           local,
                           separation,
                           context,
                           {nil, capture, Map.put(shared, :mode, :verified)}
                         )
                       end

                       fn groups, template, project ->
                         Scheduling.VerifiedFleet.run(
                           groups,
                           assets,
                           requests,
                           template,
                           project,
                           attitude,
                           context,
                           Map.take(shared, [
                             :sites,
                             :site_change_s,
                             :max_rounds,
                             :max_repairs,
                             :route_screens,
                             :audit_screens,
                             :max_trials,
                             :force_recompute
                           ]),
                           typed,
                           nodes,
                           evaluate_asset
                         )
                       end
                     end

                   Orbital.MissionAnalysis.SparseDiscovery.run(
                     assets,
                     requests,
                     selection,
                     refinement,
                     context,
                     workers,
                     if(batch_size, do: {:summary, batch_size}, else: sink),
                     analyze,
                     sparse_filter,
                     nodes,
                     schedule,
                     store
                   )
                 else
                   with {:ok, reports, sessions} <-
                          analyze_pairs(
                            assets,
                            requests,
                            context,
                            gap,
                            include_samples?,
                            refinement,
                            opportunity_search,
                            workers,
                            nodes,
                            screen
                          ) do
                     reports = filter.(reports)
                     {:ok, reports, sessions, Enum.flat_map(reports, & &1["opportunities"]), nil}
                   end
                 end
               end),
             nil <-
               replay &&
                 {:replayed,
                  Orbital.MissionAnalysis.WindowEvidence.verify!(opportunities, replay)},
             assets = Enum.map(assets, &Asset.Source.fetch!/1),
             {scheduling_us, {result, sessions, publication, selection_us}} <-
               :timer.tc(fn ->
                 {selection_us, {rows, loaded_sessions, publication}} =
                   :timer.tc(fn ->
                     if shared && shared[:additive] &&
                          is_struct(opportunities, OpportunityPartitions) do
                       {rows, ss} = OpportunityPartitions.additive_inputs(opportunities, context)
                       {rows, ss, publication_index(opportunities, rows)}
                     else
                       if match?(
                            %OpportunityPartitions{eligible_count: n} when n > 12,
                            opportunities
                          ) &&
                            shared && attitude && compact do
                         {{:feedback, opportunities, context, shared}, %{}, nil}
                       else
                         scheduling_inputs(opportunities, sessions, shared, context, separation)
                       end
                     end
                   end)

                 result =
                   Orbital.Astro.Environment.Provider.with_epoch_cache(context, fn ->
                     schedule_selected(
                       assets,
                       requests,
                       rows,
                       loaded_sessions,
                       attitude,
                       refinement,
                       separation,
                       context,
                       {scheduling, capture, contact || shared}
                     )
                   end)

                 case result do
                   {:ok, a, decisions, balances, att, %{route_sessions: sessions} = report} ->
                     publication = publication_index(opportunities, decisions)

                     {{:ok, a, decisions, balances, att, Map.delete(report, :route_sessions)},
                      sessions, publication, selection_us}

                   _ ->
                     {result, loaded_sessions, publication, selection_us}
                 end
               end),
             {:ok, activities, decisions, balances, attitude_report, search_report} <- result do
          with {verification_us, {:ok, activities}} <-
                 :timer.tc(fn ->
                   # Configured search verifies every eligible incumbent before
                   # returning it, inside its shared work scope. Repeating those
                   # callbacks here would escape the cap and duplicate work.
                   if scheduling,
                     do: {:ok, activities},
                     else:
                       verify_activity_endpoints(
                         activities,
                         assets,
                         requests,
                         sessions,
                         refinement
                       )
                 end) do
            request_by_id = Map.new(requests, &{&1.id, &1})

            asset_by_id = Map.new(assets, &{&1.id, &1})

            activities =
              Orbital.Astro.Environment.Provider.with_epoch_cache(context, fn ->
                Enum.map(activities, fn a ->
                  segment = Request.segment_description(request_by_id[a["request_id"]])
                  a = if segment, do: Map.put(a, "activity_segment", segment), else: a

                  if a["pointing_law"] do
                    id = a["asset_id"]
                    session = Map.fetch!(sessions, {id, a["request_id"]})

                    Orbital.MissionAnalysis.Attitude.Tracking.evidence(
                      a,
                      asset_by_id[id],
                      session,
                      fn asset, t ->
                        sampled_state(asset, t, refinement)
                      end
                    )
                  else
                    a
                  end
                end)
              end)

            service =
              SiteService.report(requests, activities, assets, sessions, shared, fn asset, t ->
                sampled_state(asset, t, refinement)
              end)

            if shared && shared[:additive],
              do: SiteService.verify_ledger!(service, activities, search_report["demand"])

            fold_started = System.monotonic_time(:microsecond)
            scheduled = Enum.group_by(activities, & &1["request_id"], & &1["id"])

            reports_by_request = Enum.group_by(reports, & &1["request_id"])
            {opportunities, opportunity_counts, skipped} = report_rows(opportunities, publication)
            decisions_by_request = Enum.group_by(decisions, & &1["request_id"])

            request_reports =
              Enum.map(requests, fn request ->
                pair_reports = Map.get(reports_by_request, request.id, [])
                decisions = Map.get(decisions_by_request, request.id, [])
                count = Map.get(opportunity_counts, request.id, 0)
                activity_ids = Map.get(scheduled, request.id, [])

                row = %{
                  "request_id" => request.id,
                  "activity_type" => request.activity_type,
                  "allowed_starts_at_s" => request.starts_at_s,
                  "allowed_ends_at_s" => request.ends_at_s,
                  "required_duration_s" => request.duration_s,
                  "value" => request.value,
                  "resource_costs" => request.resource_costs,
                  "opportunity_count" => count,
                  "scheduling_summary" =>
                    Scheduling.Explanation.summary(decisions, search_report, request.id),
                  "status" => if(activity_ids != [], do: "scheduled", else: "unfulfilled"),
                  "activity_ids" => activity_ids,
                  "reasons" =>
                    if(activity_ids != [],
                      do: [],
                      else:
                        if(sparse && count == 0,
                          do: Map.fetch!(elem(sparse, 1), request.id),
                          else:
                            request_reasons(
                              pair_reports,
                              decisions,
                              count,
                              MapSet.member?(skipped, request.id)
                            )
                        )
                    )
                }

                segment = Request.segment_description(request)
                if segment, do: Map.put(row, "activity_segment", segment), else: row
              end)

            {:ok,
             %{
               "format" => "mission_analysis.v1",
               "execution_boundary" => "analysis_only_no_command_execution",
               "time_system" => %{
                 "epoch_origin" => "J2000",
                 "scale" =>
                   Atom.to_string(
                     if(requests == [],
                       do: attitude.horizon.start.scale,
                       else: hd(requests).time_scale
                     )
                   )
               },
               "assumptions" =>
                 Map.merge(
                   %{"max_sample_gap_s" => gap, "asset_separation_s" => separation},
                   if(refinement,
                     do: %{
                       "window_refinement" =>
                         if(opportunity_search,
                           do: %{
                             "usage" => "checked_state_sampler_and_fixed_lookback_only",
                             "tracking_lookback_s" => refinement.tracking_lookback_s
                           },
                           else: WindowRefinement.describe(refinement)
                         )
                     },
                     else: %{}
                   )
                 )
                 |> Map.merge(
                   if(attitude, do: %{"attitude" => Policy.describe(attitude)}, else: %{})
                 ),
               "opportunity_search" =>
                 if(opportunity_search,
                   do: Orbital.MissionAnalysis.Opportunity.Policy.describe(opportunity_search),
                   else: :null
                 ),
               "attitude_planning" => attitude_report || :null,
               "model_limits" =>
                 opportunity_limits(limits_for(refinement, attitude), opportunity_search),
               "analyses" => reports,
               "requests" => request_reports,
               "opportunities" => opportunities,
               "activities" => activities,
               "selection_decisions" => decisions,
               "remaining_resource_budgets" => balances
             }
             |> then(fn report ->
               if sparse, do: Map.put(report, "sparse_discovery", elem(sparse, 0)), else: report
             end)
             |> scheduling_evidence(search_report)
             |> then(fn report ->
               if service == %{}, do: report, else: Map.put(report, "site_service", service)
             end),
             %{
               "opportunity_generation_ms" => opportunity_us / 1000,
               "scheduling_ms" => scheduling_us / 1000,
               "endpoint_verification_ms" => verification_us / 1000
             }
             |> Map.merge(if(typed, do: elem(sparse, 2), else: %{}))
             |> Map.merge(
               if directory do
                 %{
                   "partition_selection_ms" => selection_us / 1000,
                   "request_summary_ms" =>
                     (System.monotonic_time(:microsecond) - fold_started) / 1000
                 }
               else
                 %{}
               end
             )}
          else
            {_elapsed, {:error, _} = error} -> error
          end
        else
          {:replayed, windows} ->
            {:ok, windows, %{}}

          {us, {:bounded_schedule, report, times}} ->
            {:ok, report,
             Map.merge(times, %{
               "discovery_and_scheduling_ms" => us / 1000,
               "discovery_and_setup_ms" => us / 1000 - times["scheduling_coordinator_ms"]
             })}

          {_elapsed, {:error, _} = error} ->
            error

          {:error, _} = error ->
            error
        end
      end

      store = OpportunityPartitions.new(directory, typed, requests, shared)

      reason =
        cond do
          is_nil(store) or is_nil(shared) or not compact or is_nil(attitude) or
              not is_nil(scheduling) ->
            "incompatible_policy"

          shared[:additive] ->
            "site_service_barrier"

          sink != :summary or not is_nil(replay) ->
            "external_sink_or_replay"

          not is_function(refinement.route_worker, 1) ->
            "unsupported_source"

          true ->
            nil
        end

      if reason do
        case run.(store) do
          {:ok, report, times} when not is_nil(store) ->
            {:ok, report, Map.put(times, "discovery_overlap", reason)}

          result ->
            result
        end
      else
        refinement = %{refinement | screening_state: nil, discovery_shard: nil}
        {attitude, bindings} = pack_bindings(attitude)

        fold = fn reader ->
          attitude = restore_bindings(attitude, bindings)

          Orbital.Astro.Environment.Provider.with_epoch_cache(context, fn ->
            Frontier.measure(fn ->
              state_at = fn asset, t -> sampled_state(asset, t, refinement) end

              runtime =
                proposal_runtime(
                  %{initial_cache: %{}},
                  attitude,
                  refinement,
                  state_at,
                  nil,
                  true,
                  shared
                )

              Orbital.MissionAnalysis.Attitude.Evaluator.proposals(
                reader,
                assets,
                requests,
                attitude,
                context,
                shared,
                refinement,
                separation,
                state_at,
                runtime.initial_cache
              )
            end)
          end)
        end

        Frontier.run(store, assets, refinement.route_worker, fold, run)
      end
    rescue
      error in [ArgumentError, KeyError] ->
        {:error, {:invalid_mission_analysis, Exception.message(error)}}
    end
  end

  # Message copying flattens the shared request-to-mode maps. Send
  # each distinct binding once, even for a many-thousand-member fleet.
  defp pack_bindings(%{path_constraints: nil} = policy), do: {policy, []}

  defp pack_bindings(policy) do
    assets = policy.path_constraints.assets
    bindings = Enum.group_by(assets, fn {_, config} -> config.activity_modes end, &elem(&1, 0))
    stripped = Map.new(assets, fn {id, config} -> {id, %{config | activity_modes: nil}} end)
    {put_in(policy.path_constraints.assets, stripped), bindings}
  end

  defp restore_bindings(policy, bindings) do
    Enum.reduce(bindings, policy, fn {modes, ids}, policy ->
      Enum.reduce(ids, policy, fn id, p ->
        put_in(p.path_constraints.assets[id].activity_modes, modes)
      end)
    end)
  end

  defp scheduling_inputs(%OpportunityPartitions{} = store, _, shared, scene, separation) do
    chosen =
      if shared do
        Scheduling.SharedDemand.select_groups(
          OpportunityPartitions.groups(store),
          store.eligible_count,
          shared.sites,
          shared.site_change_s,
          shared.workers,
          separation,
          fn path ->
            OpportunityPartitions.reserve(
              store,
              Enum.sum(for w <- path, do: :erlang.external_size(w["id"]))
            )
          end
        )
      end

    {rows, sessions} = OpportunityPartitions.load(store, chosen, scene)

    if chosen do
      {{:selected, rows}, sessions, publication_index(store, rows)}
    else
      {rows, sessions, {:materialized, rows, store.counts}}
    end
  end

  defp scheduling_inputs(rows, sessions, _, _, _), do: {rows, sessions, nil}

  defp publication_index(store, rows) do
    proposed = Enum.frequencies_by(rows, & &1["request_id"])

    skipped =
      for {id, count} <- store.counts,
          count > Map.get(proposed, id, 0),
          into: MapSet.new(),
          do: id

    OpportunityPartitions.reserve(store, :erlang.external_size(skipped))
    %{store: store, skipped: skipped}
  end

  defp report_rows(_, {:materialized, rows, counts}), do: {rows, counts, MapSet.new()}

  defp report_rows(_, %{store: store, skipped: skipped}) do
    {store, store.counts, skipped}
  end

  defp report_rows(rows, nil),
    do: {rows, Enum.frequencies_by(rows, & &1["request_id"]), MapSet.new()}

  defp indexed_within_budget?(assets, select, context, refinement, policy, limit) do
    Enum.reduce_while(assets, 0, fn asset, used ->
      work = candidate_work(asset, select.(asset), refinement, context, policy)
      if used + work <= limit, do: {:cont, used + work}, else: {:halt, false}
    end) != false
  end

  defp candidate_work(asset, requests, refinement, context, policy) do
    count = grid_size(asset, refinement, policy)

    Enum.reduce(requests, 0, fn request, sum ->
      sum +
        Screening.indexed_samples(
          refinement,
          asset,
          request,
          context,
          policy.max_check_step_s,
          count
        )
    end)
  end

  defp grid_size(asset, refinement, policy) do
    states = asset.trajectory.states

    duration =
      Orbital.Foundation.Epoch.to_seconds(List.last(states).epoch) -
        Orbital.Foundation.Epoch.to_seconds(hd(states).epoch)

    max(sample_count(asset, refinement), ceil(duration / policy.max_check_step_s) + 1)
  end

  defp sample_count(asset, refinement),
    do:
      max(
        length(asset.trajectory.states),
        if(refinement, do: refinement.minimum_sample_count, else: 0)
      )

  defp scheduling_evidence(report, %{"contact_allocation" => ledger}) do
    report
    |> Map.put("contact_allocation", ledger)
    |> Map.update!("model_limits", fn limits ->
      [
        "chronological RF allocation with sampled link checks; no global optimality claim"
        | limits --
            [
              "one asset and one continuous activity per fulfilled request",
              "deterministic value-first greedy scheduling; no global optimality claim"
            ]
      ]
    end)
  end

  defp scheduling_evidence(report, nil), do: report

  defp scheduling_evidence(report, %{"strategy" => "shared_site_demand"} = search) do
    limits =
      Enum.reject(
        report["model_limits"],
        &(&1 in [
            "one asset and one continuous activity per fulfilled request",
            "deterministic value-first greedy scheduling; no global optimality claim"
          ])
      )

    report
    |> Map.put("scheduling_search", search)
    |> Map.put("model_limits", [
      if(search["status"] == "atomic_site_sets",
        do:
          if(search["demand"]["coverage"],
            do:
              "sampled chronological relays with variable booking lengths; no global optimality claim",
            else:
              "sampled site targets on chronological service cells; no global optimality claim"
          ),
        else:
          "fixed service durations against site demand; fleet allocation is asset-order dependent"
      )
      | limits
    ])
  end

  defp scheduling_evidence(report, search) do
    report
    |> Map.put("scheduling_search", search)
    |> Map.update!("model_limits", fn limits ->
      Enum.map(limits, fn
        "deterministic value-first greedy scheduling; no global optimality claim" ->
          "bounded opportunity-priority search with shared feasibility evaluation; no global optimality claim"

        "no automatic repair, mission-plan import, approval, or execution authority" ->
          "no rolling operational repair, mission-plan import, approval, or execution authority"

        other ->
          other
      end)
    end)
  end

  defp limits_for(refinement, attitude) do
    limits =
      if refinement,
        do: [
          "eligible-side brackets refine observed transitions; no guarantee of continuous feasibility"
          | List.delete(
              @limits,
              "opportunities end at observed eligible samples; no extrapolation or root finding"
            )
        ],
        else: @limits

    limits =
      if attitude,
        do: [
          "sampled kinematic attitude support; no actuator, disturbance, or achieved attitude validation"
          | List.delete(
              limits,
              "declared asset separation; no initial-attitude acquisition or slew simulation"
            )
        ],
        else: limits

    if attitude && attitude.resources,
      do: [
        "declared dynamic resource models at tested integration cadences; no hardware validation"
        | List.delete(
            limits,
            "declared non-replenishing resource budgets; no subsystem simulation"
          )
      ],
      else: limits
  end

  defp schedule_selected(
         assets,
         requests,
         opportunities,
         sessions,
         attitude,
         refinement,
         separation,
         context,
         {scheduling, capture, shared}
       ) do
    if shared && scheduling, do: raise(ArgumentError, "choose one scheduling policy")

    feedback? = match?({:feedback, _, _, _}, opportunities)
    selected? = match?({:selected, _}, opportunities)
    opportunities = if selected?, do: elem(opportunities, 1), else: opportunities

    protected =
      Scheduling.Commitments.bind!(
        if(scheduling, do: scheduling.protected_activities, else: []),
        if(feedback?, do: [], else: opportunities),
        requests,
        assets,
        separation
      )

    prepared =
      if attitude,
        do:
          Orbital.MissionAnalysis.Attitude.Evaluator.prepare(
            assets,
            requests,
            sessions,
            attitude,
            context
          ),
        else: {:ok, nil}

    with {:ok, runtime} <- prepared do
      state_at = fn asset, t -> sampled_state(asset, t, refinement) end

      runtime =
        if runtime,
          do: Orbital.MissionAnalysis.Attitude.Detours.bind(runtime, refinement, state_at)

      asset_map = Map.new(assets, &{&1.id, &1})

      singleton =
        if is_nil(shared) and Enum.any?(requests, &SiteService.additive?/1) do
          fn r, id, t ->
            SiteService.meets?(r, asset_map[id], sessions[{id, r.id}], t, state_at)
          end
        end

      runtime =
        if singleton && runtime,
          do: put_in(runtime, [:initial_cache, :singleton_service], singleton),
          else: runtime

      runtime =
        proposal_runtime(
          runtime,
          attitude,
          refinement,
          state_at,
          capture,
          feedback? ||
            (attitude != nil and shared != nil and
               (shared[:additive] == true or is_map(shared[:plan]))),
          shared
        )

      runtime =
        with %{workers: capacity} <-
               (case opportunities do
                  {:feedback, store, _, _} -> store.budget
                  _ -> shared[:admission]
                end),
             %{horizon: h, path_constraints: p} when not is_nil(h) and not is_nil(p) <- attitude,
             workers when workers > 1 <- min(shared.workers, capacity) do
          runtime
          |> lookahead(
            :horizon_lookahead,
            refinement && refinement.idle_horizon_bounds && p.compact_replay,
            workers,
            context,
            fn -> Orbital.MissionAnalysis.Screening.horizon_projector(refinement, context) end
          )
          |> lookahead(
            :resource_lookahead,
            refinement && refinement.idle_battery_bounds &&
              match?(%{compact_replay: true}, attitude.resources),
            workers,
            context,
            fn -> Orbital.MissionAnalysis.Screening.resource_projector(refinement, context) end
          )
        else
          _ -> runtime
        end

      physical = fn ordered, reservations ->
        if attitude do
          Orbital.MissionAnalysis.Attitude.Evaluator.evaluate(
            runtime,
            ordered,
            refinement,
            separation,
            state_at,
            reservations,
            not is_nil(shared)
          )
        else
          Scheduling.StaticEvaluator.evaluate(
            assets,
            requests,
            ordered,
            separation,
            reservations,
            not is_nil(shared),
            singleton
          )
        end
      end

      evaluator = fn ordered, reservations ->
        Budget.trial(ordered, reservations, fn -> physical.(ordered, reservations) end)
      end

      verify_endpoints = fn activities ->
        case verify_activity_endpoints(activities, assets, requests, sessions, refinement) do
          {:error,
           {:activity_endpoint_verification_failed, {:scheduled_endpoint_ineligible, _}} = reason} ->
            {:invalid, reason}

          other ->
            other
        end
      end

      verifier = fn activities ->
        Budget.guard(fn -> verify_endpoints.(activities) end)
      end

      Budget.run(
        scheduling != nil and (scheduling.maintenance != nil or scheduling.work_budget != nil),
        if(scheduling, do: scheduling.work_budget, else: nil),
        fn ->
          cond do
            shared && shared[:plan] ->
              sample = fn w, t ->
                {:ok, state} = state_at.(asset_map[w.asset], t)
                r = w.row["request_id"]
                config = attitude.assets[w.asset].pointing_configurations[w.model]
                w.model.contact_sample(state, sessions[{w.asset, r}], config)
              end

              case physical.({:contacts, opportunities, Map.put(shared, :sample, sample)}, []) do
                {:ok, a, d, b, {:sets, att, bookings}} ->
                  ledger = Scheduling.ContactLedger.build(shared, bookings, requests)

                  {:ok, a, d, b, att,
                   %{
                     "contact_allocation" => ledger,
                     "trials" => [],
                     "status" => "chronological_contacts"
                   }}

                other ->
                  other
              end

            shared && shared[:mode] == :verified ->
              [asset] = assets

              replay = fn bookings, energy? ->
                Orbital.MissionAnalysis.Attitude.Evaluator.replay_trial(
                  put_in(runtime, [:initial_cache, :energy_screen], energy?),
                  bookings,
                  refinement,
                  separation,
                  state_at
                )
              end

              screen = fn slots ->
                Orbital.MissionAnalysis.Attitude.Evaluator.screen_slots(
                  runtime,
                  asset,
                  slots,
                  state_at
                )
              end

              shared =
                if refinement && refinement.standby_bounds &&
                     attitude.assets[asset.id][:wait_policy] do
                  Map.put(shared, :audit_route, fn bookings ->
                    # Exact sampled paths include the standby proof in their key.
                    # A full replay with no proof cannot hit a certified hold.
                    Orbital.MissionAnalysis.Attitude.Evaluator.replay_bookings(
                      runtime,
                      bookings,
                      %{refinement | standby_bounds: false},
                      separation,
                      state_at
                    )
                  end)
                else
                  shared
                end

              Scheduling.VerifiedRoute.run(
                asset,
                opportunities,
                runtime,
                shared,
                separation,
                screen,
                replay,
                verify_endpoints
              )

            shared && shared[:additive] ->
              input =
                if attitude,
                  do: {:sets, opportunities, shared, sessions, state_at, asset_map},
                  else: {:sets, opportunities, shared, sessions, state_at}

              case Scheduling.SharedDemand.evaluate_routes(
                     input,
                     Map.new(requests, &{&1.id, &1}),
                     shared.sites,
                     physical
                   ) do
                {:ok, a, d, b, att, report} ->
                  used = MapSet.new(d, & &1["opportunity_id"])

                  skipped =
                    for row <- opportunities,
                        not MapSet.member?(used, row["id"]),
                        do: Scheduling.SharedDemand.skipped_decision(row)

                  {:ok, a, d ++ skipped, b, att,
                   Map.merge(report, %{
                     "status" => "atomic_site_sets",
                     "proposed_count" =>
                       Enum.count(d, &Scheduling.SharedDemand.proposed?(&1, true)),
                     "accepted_count" => length(a),
                     "shortlisted_count" => length(d),
                     "ledger_feedback" => true
                   })}

                other ->
                  other
              end

            feedback? ->
              Scheduling.SharedDemand.evaluate_routes(
                opportunities,
                runtime.requests,
                shared.sites,
                physical
              )

            selected? ->
              Scheduling.SharedDemand.evaluate_selected(
                opportunities,
                Scheduling.SharedDemand.request_map!(requests, shared.sites),
                shared.sites,
                physical
              )

            shared ->
              Scheduling.SharedDemand.schedule(
                opportunities,
                requests,
                shared,
                separation,
                physical
              )

            scheduling && scheduling.maintenance ->
              Scheduling.Maintenance.run(
                opportunities,
                requests,
                assets,
                separation,
                scheduling,
                evaluator,
                verifier
              )

            true ->
              Scheduling.run(
                opportunities,
                requests,
                &evaluator.(&1, protected),
                scheduling,
                verifier
              )
          end
        end
      )
    end
  end

  defp proposal_runtime(runtime, attitude, refinement, state_at, capture, feedback?, shared) do
    runtime =
      if attitude && refinement && (refinement.path_batch || refinement.moving_limb) do
        put_in(runtime, [:initial_cache, :path_source], {state_at, refinement})
      else
        runtime
      end

    runtime =
      if attitude && refinement && refinement.idle_horizon_bounds do
        put_in(runtime, [:initial_cache, :idle_horizon_source], {state_at, refinement})
      else
        runtime
      end

    runtime =
      if attitude && refinement && refinement.idle_battery_bounds do
        put_in(runtime, [:initial_cache, :idle_battery_source], {state_at, refinement})
      else
        runtime
      end

    runtime =
      if capture && runtime,
        do: put_in(runtime, [:initial_cache, :verification_capture], capture),
        else: runtime

    if feedback? && Map.get(shared, :route_screens, true) &&
         attitude.path_constraints && attitude.path_constraints.compact_replay do
      runtime
      |> put_in([:initial_cache, :route_screens], true)
      |> put_in([:initial_cache, :energy_screen], true)
      |> put_in(
        [:initial_cache, :battery_checkpoints],
        Map.get(shared, :battery_checkpoints, true)
      )
    else
      if runtime && shared && shared[:route_screens] == false,
        do: put_in(runtime, [:initial_cache, :route_screens], false),
        else: runtime
    end
  end

  defp lookahead(runtime, key, enabled, workers, context, projector) do
    with project_asset when is_function(project_asset, 1) <- enabled && projector.() do
      project = fn id ->
        shard = project_asset.(id)

        fn work ->
          local = shard.()
          sample = fn asset, t -> sampled_state(asset, t, local) end

          Orbital.Astro.Environment.Provider.with_epoch_cache(context, fn ->
            work.(sample, local)
          end)
        end
      end

      put_in(runtime, [:initial_cache, key], {workers, project})
    else
      _ -> runtime
    end
  end

  defp verify_activity_endpoints(activities, _assets, _requests, _sessions, nil),
    do: {:ok, activities}

  defp verify_activity_endpoints(activities, assets, requests, sessions, policy) do
    assets = Map.new(assets, &{&1.id, &1})
    requests = Map.new(requests, &{&1.id, &1})

    Enum.reduce_while(activities, {:ok, []}, fn activity, {:ok, checked} ->
      asset = assets[activity["asset_id"]]
      request = requests[activity["request_id"]]

      session = Map.fetch!(sessions, {asset.id, request.id})

      result =
        with {:ok, first} <- sample_at(asset, request, session, activity["starts_at_s"], policy),
             {:ok, last} <- sample_at(asset, request, session, activity["ends_at_s"], policy) do
          cond do
            not first["feasible"] or not last["feasible"] ->
              {:error, {:scheduled_endpoint_ineligible, activity["id"]}}

            SiteService.additive?(request) && request.model.site_service(request)["coverage"] ->
              verify_relay_samples(asset, request, session, activity, policy, first, last)

            true ->
              {:ok, [first, last]}
          end
        end

      case result do
        {:ok, samples} ->
          {:cont,
           {:ok,
            [
              Map.merge(activity, %{
                "endpoint_samples" => samples,
                "endpoint_evaluation_count" => 2
              })
              | checked
            ]}}

        {:error, reason} ->
          {:halt, {:error, {:activity_endpoint_verification_failed, reason}}}
      end
    end)
    |> case do
      {:ok, checked} -> {:ok, Enum.reverse(checked)}
      error -> error
    end
  end

  # Refined coverage has its own one-second grid even if the attitude policy
  # uses a different cadence. Retain only the existing endpoint evidence.
  defp verify_relay_samples(asset, request, session, activity, policy, first, last) do
    a = activity["starts_at_s"]
    b = activity["ends_at_s"]

    Enum.reduce_while(1..(ceil(b - a) - 1)//1, {:ok, [first, last]}, fn i, acc ->
      case sample_at(asset, request, session, a + i, policy) do
        {:ok, %{"feasible" => true}} -> {:cont, acc}
        {:ok, _} -> {:halt, {:error, {:coverage_sample_ineligible, activity["id"], a + i}}}
        error -> {:halt, error}
      end
    end)
  end

  defp options!(opts) do
    unless is_list(opts) and Keyword.keyword?(opts) and
             length(Keyword.keys(opts)) == length(Enum.uniq(Keyword.keys(opts))) and
             Keyword.keys(opts) --
               [
                 :max_sample_gap_s,
                 :asset_separation_s,
                 :include_samples,
                 :screen_pairs,
                 :discovery_workers,
                 :discovery_sink,
                 :sparse_grid_budget,
                 :admission,
                 :shared_demand,
                 :contact_plan,
                 :verification_sink,
                 :report_sink,
                 :discovery_nodes,
                 :window_refinement,
                 :opportunity_search,
                 :attitude,
                 :scheduling
               ] ==
               [] do
      raise ArgumentError, "invalid mission analysis options"
    end

    gap = Arguments.positive!(Keyword.fetch!(opts, :max_sample_gap_s), "max_sample_gap_s")

    separation =
      Arguments.number!(
        Keyword.fetch!(opts, :asset_separation_s),
        "asset_separation_s",
        0,
        1.0e12
      )

    include = Keyword.get(opts, :include_samples, true)
    unless is_boolean(include), do: raise(ArgumentError, "include_samples must be boolean")

    refinement =
      case Keyword.get(opts, :window_refinement) do
        nil ->
          nil

        %WindowRefinement{} = r ->
          max_logical =
            cond do
              opts[:admission] -> Admission.integer_limit()
              opts[:discovery_sink] -> Admission.legacy_grid()
              true -> 10_000
            end

          unless is_integer(r.minimum_sample_count) and r.minimum_sample_count in 0..max_logical,
            do: raise(ArgumentError, "invalid logical sample count")

          WindowRefinement.new!(
            state_at: r.state_at,
            tracking_lookback_s: r.tracking_lookback_s,
            time_tolerance_s: r.time_tolerance_s,
            max_extra_evaluations: r.max_extra_evaluations
          )
          |> Map.put(:route_worker, r.route_worker)
          |> Map.put(:time_blocks, r.time_blocks)
          |> Map.put(:summarize_empty_intervals, r.summarize_empty_intervals)
          |> Map.put(:batch_scan, r.batch_scan)
          |> Map.put(:search_backend, r.search_backend)
          |> Map.put(:minimum_sample_count, r.minimum_sample_count)
          |> Map.put(:screening, r.screening)
          |> Map.put(:screening_state, r.screening_state)
          |> Map.put(:discovery_shard, r.discovery_shard)
          |> Map.put(:standby_bounds, not include and r.standby_bounds)
          |> Map.put(:idle_horizon_bounds, not include and r.idle_horizon_bounds)
          |> Map.put(:idle_battery_bounds, not include and r.idle_battery_bounds)
          |> Map.put(:path_batch, if(not include, do: r.path_batch))
          |> Map.put(:moving_limb, not include and r.moving_limb)
          |> Map.put(:interval_checks, if(include, do: [], else: r.interval_checks))
          |> Map.put(:path_state, if(opts[:include_samples] == false, do: r.path_state))

        _ ->
          raise ArgumentError, "window_refinement must be a WindowRefinement policy"
      end

    attitude =
      case Keyword.get(opts, :attitude) do
        nil -> nil
        %Policy{} = p -> Policy.validate!(p)
        _ -> raise ArgumentError, "attitude must be an Attitude.Policy"
      end

    if attitude != nil and refinement == nil,
      do:
        raise(
          ArgumentError,
          "attitude planning requires an explicit window refinement/state sampling policy"
        )

    opportunity_search =
      case Keyword.get(opts, :opportunity_search) do
        nil ->
          nil

        %Orbital.MissionAnalysis.Opportunity.Policy{} = p ->
          Orbital.MissionAnalysis.Opportunity.Policy.new!(
            Map.from_struct(p)
            |> Map.to_list()
          )

        _ ->
          raise ArgumentError, "opportunity_search must be an Opportunity.Policy"
      end

    if opportunity_search && refinement == nil,
      do:
        raise(
          ArgumentError,
          "opportunity search requires an explicit checked state sampling/refinement policy"
        )

    scheduling =
      case Keyword.get(opts, :scheduling) do
        nil -> nil
        %Scheduling.Policy{} = p -> Scheduling.Policy.validate!(p)
        _ -> raise ArgumentError, "scheduling must be a Scheduling.Policy"
      end

    if scheduling &&
         (scheduling.strategy != Scheduling.Greedy or scheduling.protected_activities != [] or
            scheduling.maintenance != nil) &&
         attitude &&
         attitude.horizon == nil,
       do:
         raise(ArgumentError, "alternative physical scheduling requires an explicit full horizon")

    if scheduling && scheduling.maintenance && (attitude == nil or attitude.horizon == nil),
      do:
        raise(
          ArgumentError,
          "automatic maintenance requires physical evaluation and a full horizon"
        )

    {gap, separation, include, refinement, attitude, opportunity_search, scheduling}
  end

  defp validate_inputs!(assets, requests, attitude) do
    unless is_list(assets) and assets != [] and is_list(requests) and
             (requests != [] or (attitude != nil and attitude.horizon != nil)),
           do:
             raise(
               ArgumentError,
               "nonempty assets and requests required; empty requests require an explicit attitude horizon"
             )

    unique_ids!(assets)
    unique_ids!(requests)

    if Enum.any?(requests, &(&1.segment != nil)) and (attitude == nil or attitude.horizon == nil),
      do:
        raise(ArgumentError, "activity segments require explicit attitude and horizon evaluation")

    unless length(Enum.uniq(Enum.map(requests, & &1.time_scale))) <= 1,
      do: raise(ArgumentError, "requests must share one explicit time scale")

    Enum.each(requests, fn %Request{} = r ->
      Request.new!(r.id, r.model, r.subject,
        activity_type: r.activity_type,
        starts_at_s: r.starts_at_s,
        ends_at_s: r.ends_at_s,
        duration_s: r.duration_s,
        time_scale: r.time_scale,
        value: r.value,
        parameters: r.parameters,
        resource_costs: r.resource_costs,
        segment: r.segment
      )
    end)

    scale = if requests == [], do: attitude.horizon.start.scale, else: hd(requests).time_scale

    Enum.each(assets, fn
      %Asset.Source{first_epoch: first, last_epoch: last} ->
        unless first.scale == scale and last.scale == scale and
                 Orbital.Foundation.Epoch.to_seconds(first) <
                   Orbital.Foundation.Epoch.to_seconds(last),
               do: raise(ArgumentError, "invalid spacecraft source coverage")

      %Asset{} = asset ->
        Asset.validate_trajectory!(asset, scale)
    end)
  end

  defp unique_ids!(values) do
    ids = Enum.map(values, &Arguments.id!(&1.id))
    if length(ids) != length(Enum.uniq(ids)), do: raise(ArgumentError, "duplicate mission IDs")
  end

  defp analyze_pairs(
         assets,
         requests,
         context,
         gap,
         include?,
         refinement,
         opportunity_search,
         workers,
         nodes,
         screen
       ) do
    sources = shared_search_sources(requests, context, refinement)

    analyze = fn chunk, policy ->
      for_asset = fn asset ->
        geometry = if screen, do: PairScreen.prepare_all(asset, requests, context)

        fn request ->
          analyze_pair(
            asset,
            request,
            context,
            gap,
            include?,
            policy,
            opportunity_search,
            geometry
          )
        end
      end

      run = fn -> analyze_assets(chunk, requests, sources, for_asset, policy != nil) end

      if policy do
        Orbital.Astro.Environment.Provider.with_epoch_cache(context, run)
      else
        run.()
      end
    end

    # At most 16 spacecraft per worker message, including for large fleets.
    chunk_size = max(1, min(16, ceil(length(assets) / workers)))
    chunks = Stream.chunk_every(assets, chunk_size)

    cond do
      workers == 1 and nodes == [node()] ->
        analyze.(assets, refinement)

      refinement == nil ->
        DiscoveryBatch.run(chunks, workers, nodes, fn chunk -> analyze.(chunk, nil) end)

      true ->
        jobs =
          Stream.map(chunks, fn chunk ->
            input =
              refinement.discovery_shard.(
                refinement.state_at,
                refinement.screening_state,
                context,
                Enum.map(chunk, & &1.id)
              )

            {chunk, input}
          end)

        # Never capture fleet-wide sampler or lookup closures in a worker.
        template = %{
          refinement
          | state_at: nil,
            screening_state: nil,
            path_state: nil,
            discovery_shard: nil
        }

        DiscoveryBatch.run(
          jobs,
          workers,
          nodes,
          fn {chunk, shard} ->
            {sampler, lookup} = shard.()
            analyze.(chunk, %{template | state_at: sampler, screening_state: lookup})
          end,
          context
        )
    end
  end

  defp analyze_assets(assets, requests, sources, analyze, keep_sessions?) do
    Enum.reduce_while(assets, {:ok, [], %{}}, fn asset, acc ->
      case analyze_asset(asset, requests, sources, analyze.(asset), acc, keep_sessions?) do
        {:ok, _, _} = result -> {:cont, result}
        error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, reports, sessions} -> {:ok, Enum.reverse(reports), sessions}
      error -> error
    end
  end

  # Models that declare `shared_search_key/1` read only the physical request fields,
  # so requests with an equal key share one search. Opaque providers (whose samples
  # are not deterministic), caller-owned refinement functions and activity segments
  # keep their original evaluation order and invocation semantics.
  defp shared_search_sources(requests, context, nil) do
    if Orbital.Astro.Environment.Provider.deterministic?(context) do
      requests
      |> Enum.filter(&is_nil(&1.segment))
      |> Enum.flat_map(fn request ->
        case shared_search_key(request) do
          nil -> []
          key -> [{{request.model, key}, request}]
        end
      end)
      |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
      |> Enum.flat_map(fn
        {_, [_]} -> []
        {_, [first | _] = group} -> Enum.map(group, &{&1.id, first.id})
      end)
      |> Map.new()
    else
      %{}
    end
  end

  defp shared_search_sources(_, _, _), do: %{}

  defp shared_search_key(%{model: model} = request) do
    if Code.ensure_loaded?(model) and function_exported?(model, :shared_search_key, 1),
      do: model.shared_search_key(request)
  end

  defp analyze_asset(asset, requests, sources, analyze, {:ok, reports, sessions}, keep_sessions?) do
    Enum.reduce_while(requests, {reports, sessions, %{}}, fn request, {rows, sessions, shared} ->
      source_id = sources[request.id]

      result =
        if source_id && source_id != request.id do
          original = Map.fetch!(shared, source_id)

          opportunities =
            original["opportunities"]
            |> Enum.with_index(1)
            |> Enum.map(fn {o, i} ->
              %{o | "request_id" => request.id, "id" => opportunity_id(asset.id, request.id, i)}
            end)

          {:ok, %{original | "request_id" => request.id, "opportunities" => opportunities},
           sessions[{asset.id, source_id}]}
        else
          analyze.(request)
        end

      case result do
        {:ok, report, session} ->
          shared =
            if source_id == request.id, do: Map.put(shared, source_id, report), else: shared

          sessions =
            if keep_sessions? or SiteService.additive?(request),
              do: Map.put(sessions, {asset.id, request.id}, session),
              else: sessions

          {:cont, {[report | rows], sessions, shared}}

        {:error, reason} ->
          {:halt, {:error, {:model_error, asset.id, request.id, reason}}}
      end
    end)
    |> case do
      {:error, _} = error -> error
      {rows, sessions, _} -> {:ok, rows, sessions}
    end
  end

  defp opportunity_id(asset, request, index),
    do: "opportunity:#{byte_size(asset)}:#{asset}:#{byte_size(request)}:#{request}:#{index}"

  # A planned batch has one validated payload and one immutable trajectory.
  # Keep model validation and the normal coverage, exclusion and evidence path.
  defp batch_analyzer(asset, candidates, context, gap, local, policy) do
    plans = local.pair_plans

    case candidates do
      [%{model: model} | _] when map_size(plans) > 0 ->
        if Enum.all?(candidates, &(&1.model == model and is_map_key(plans, &1.id))) do
          base = pair_base(asset, model)

          fn request ->
            {session, assumptions, _} = Map.fetch!(plans, request.id)

            evaluated_pair(
              Map.put(base, "request_id", request.id),
              asset,
              request,
              session,
              assumptions,
              gap,
              local,
              policy,
              false
            )
          end
        else
          &discovery_pair(asset, &1, context, gap, local, policy)
        end

      _ ->
        &discovery_pair(asset, &1, context, gap, local, policy)
    end
  end

  @doc false
  def discovery_pair(asset, request, context, gap, refinement, policy) do
    analyze_pair(asset, request, context, gap, false, refinement, policy, nil)
  end

  defp pair_base(asset, model) do
    unless Code.ensure_loaded?(model) and function_exported?(model, :prepare, 3) and
             function_exported?(model, :evaluate, 3) and
             function_exported?(model, :capabilities, 0),
           do: raise(ArgumentError, "model must implement MissionAnalysis.Model")

    %{
      "asset_id" => asset.id,
      "model" => JsonSafety.normalize_input!(model.capabilities(), "model capabilities"),
      "trajectory_assumptions" =>
        JsonSafety.normalize_input!(asset.trajectory.assumptions, "trajectory assumptions")
    }
  end

  defp analyze_pair(
         asset,
         request,
         context,
         gap,
         include?,
         refinement,
         opportunity_search,
         geometry
       ) do
    model = request.model

    base = Map.put(pair_base(asset, model), "request_id", request.id)

    capability =
      if request.segment && request.segment.asset_id != asset.id,
        do: :segment_asset_mismatch,
        else: Map.fetch(asset.capabilities, model)

    case capability do
      :segment_asset_mismatch ->
        {:ok,
         Map.merge(base, %{
           "status" => "activity_segment_asset_mismatch",
           "opportunities" => [],
           "failed_check_counts" => %{}
         }), nil}

      :error ->
        {:ok,
         Map.merge(base, %{
           "status" => "capability_unavailable",
           "opportunities" => [],
           "failed_check_counts" => %{}
         }), nil}

      {:ok, config} ->
        with {:ok, session, assumptions} <- prepare_model(model, request, config, context) do
          case PairScreen.reject(geometry, request, gap) do
            nil ->
              evaluated_pair(
                base,
                asset,
                request,
                session,
                assumptions,
                gap,
                refinement,
                opportunity_search,
                include?
              )

            evidence ->
              status =
                if evidence["samples_in_request_window"] == 0,
                  do: "no_ephemeris_samples_in_request_window",
                  else: "no_sample_supported_opportunity"

              report =
                Map.merge(base, %{
                  "status" => status,
                  "assumptions" => JsonSafety.normalize_input!(assumptions, "model assumptions"),
                  "evaluated_sample_count" => 0,
                  "feasible_sample_count" => 0,
                  "failed_check_counts" => %{},
                  "opportunities" => [],
                  "sampled_pair_screen" => evidence
                })

              {:ok, report, session}
          end
        end
    end
  end

  defp evaluated_pair(
         base,
         asset,
         request,
         session,
         assumptions,
         gap,
         refinement,
         opportunity_search,
         include?
       ) do
    with {:ok, windows, samples, extra_count, event_evidence} <-
           pair_windows(
             asset,
             if(request.segment, do: request.segment.request, else: request),
             session,
             gap,
             refinement,
             opportunity_search,
             include?
           ) do
      # A segment inherits the original physical request window and its
      # discovery margins. Reapplying those margins to a five-second prefix
      # would erase the reserved slot or fail on a coarse discovery grid.
      # Profiles/endpoints and complete subsystem checks still re-evaluate
      # the exact segment against the current declared environment.
      windows =
        if request.segment,
          do:
            Enum.flat_map(windows, fn window ->
              a = max(window["starts_at_s"], request.starts_at_s)
              b = min(window["ends_at_s"], request.ends_at_s)

              if b > a,
                do: [
                  window
                  |> Map.put("starts_at_s", a)
                  |> Map.put("ends_at_s", b)
                  |> Map.put("segment_source_window", window)
                  |> Map.put("sample_count_scope", "original_physical_request_window")
                ],
                else: []
            end),
          else: windows

      opportunities =
        windows
        |> Enum.filter(&(&1["ends_at_s"] - &1["starts_at_s"] >= request.duration_s))
        |> Enum.with_index(1)
        |> Enum.map(fn {window, index} ->
          %{
            "id" => opportunity_id(asset.id, request.id, index),
            "asset_id" => asset.id,
            "request_id" => request.id,
            "activity_type" => request.activity_type,
            "starts_at_s" => window["starts_at_s"],
            "ends_at_s" => window["ends_at_s"],
            "sample_count" => window["sample_count"]
          }
          |> Map.merge(
            if(event_evidence,
              do: %{"window_evidence" => Map.get(window, "segment_source_window", window)},
              else: %{}
            )
          )
          |> then(fn opportunity ->
            if request.segment,
              do: Map.put(opportunity, "activity_segment", Request.segment_description(request)),
              else: opportunity
          end)
        end)

      failures =
        samples
        |> Enum.flat_map(& &1["checks"])
        |> Enum.reject(& &1["passed"])
        |> Enum.frequencies_by(& &1["id"])

      totals = if event_evidence, do: event_evidence["block_sample_counts"]

      status =
        cond do
          event_evidence &&
              event_evidence["status"] in [
                "no_state_coverage",
                "model_opportunity_constraints_unavailable"
              ] ->
            event_evidence["status"]

          event_evidence && opportunities == [] && event_evidence["windows"] != [] ->
            "no_conservative_opportunity"

          event_evidence && opportunities == [] && event_evidence["status"] == "unknown" ->
            "opportunity_search_incomplete"

          event_evidence && opportunities == [] ->
            "no_conservative_opportunity"

          samples == [] and opportunities == [] ->
            "no_ephemeris_samples_in_request_window"

          opportunities == [] ->
            "no_sample_supported_opportunity"

          true ->
            "opportunities_found"
        end

      report =
        Map.merge(base, %{
          "status" => status,
          "assumptions" => JsonSafety.normalize_input!(assumptions, "model assumptions"),
          "evaluated_sample_count" => if(totals, do: totals["evaluated"], else: length(samples)),
          "feasible_sample_count" =>
            if(totals, do: totals["feasible"], else: Enum.count(samples, & &1["feasible"])),
          "failed_check_counts" => if(totals, do: totals["failures"], else: failures),
          "opportunities" => opportunities
        })

      report =
        if refinement && opportunity_search == nil,
          do:
            Map.merge(report, %{
              "window_evidence" => windows,
              "transition_refinement_evaluation_count" => extra_count
            }),
          else: report

      report =
        if event_evidence,
          do: Map.put(report, "opportunity_evidence", event_evidence),
          else: report

      {:ok, if(include?, do: Map.put(report, "samples", samples), else: report), session}
    end
  end

  defp pair_windows(asset, request, session, gap, refinement, nil, _include?) do
    with {:ok, samples} <- evaluate_samples(asset, request, session, gap, refinement),
         {:ok, windows, samples, count} <-
           analyze_windows(asset, request, session, samples, gap, refinement),
         do: {:ok, windows, samples, count, nil}
  end

  defp pair_windows(asset, request, session, _gap, refinement, policy, include?) do
    with {:ok, windows, samples, evidence} <-
           Orbital.MissionAnalysis.Opportunity.Runner.run(
             asset,
             request,
             session,
             refinement,
             policy,
             if(include?, do: true, else: :summary)
           ),
         do: {:ok, windows, samples, 0, evidence}
  end

  defp opportunity_limits(limits, nil), do: limits

  defp opportunity_limits(limits, _) do
    [
      "constraint intersections use conservative numerical bounds and explicit mission timing margins; neither bounds physical uncertainty",
      "shared scalar search has finite discovery coverage; unknown spans are excluded; no continuous feasibility proof"
      | Enum.reject(
          limits,
          &(&1 in [
              "opportunities end at observed eligible samples; no extrapolation or root finding",
              "eligible-side brackets refine observed transitions; no guarantee of continuous feasibility"
            ])
        )
    ]
  end

  defp prepare_model(model, request, config, context) do
    original = if request.segment, do: request.segment.request, else: request

    case model.prepare(original, config, context) do
      {:ok, session, assumptions} when is_map(assumptions) -> {:ok, session, assumptions}
      {:error, reason} -> {:error, reason}
      _ -> {:error, :invalid_model_preparation}
    end
  end

  defp evaluate_samples(asset, request, session, gap, refinement) do
    asset.trajectory.states
    |> Enum.reduce_while({:ok, [], nil}, fn state, {:ok, samples, previous} ->
      t = Orbital.Foundation.Epoch.to_seconds(state.epoch)

      cond do
        t > request.ends_at_s ->
          {:halt, {:ok, samples, previous}}

        t >= request.starts_at_s ->
          prior =
            if previous && t - Orbital.Foundation.Epoch.to_seconds(previous.epoch) <= gap,
              do: previous,
              else: nil

          result =
            if refinement,
              do: sample_at(asset, request, session, t, refinement),
              else: evaluate_result(request.model, session, state, prior)

          case result do
            {:ok, sample} -> {:cont, {:ok, [sample | samples], state}}
            {:error, reason} -> {:halt, {:error, reason}}
          end

        true ->
          {:cont, {:ok, samples, state}}
      end
    end)
    |> case do
      {:ok, samples, _} -> {:ok, Enum.reverse(samples)}
      error -> error
    end
  end

  defp analyze_windows(_asset, _request, _session, samples, gap, nil) do
    result =
      Enum.map(windows(samples, gap), fn w ->
        %{
          "starts_at_s" => hd(w)["epoch_s"],
          "ends_at_s" => List.last(w)["epoch_s"],
          "sample_count" => length(w)
        }
      end)

    {:ok, result, samples, 0}
  end

  defp analyze_windows(asset, request, session, samples, gap, refinement) do
    states = asset.trajectory.states
    start = max(request.starts_at_s, Orbital.Foundation.Epoch.to_seconds(hd(states).epoch))
    stop = min(request.ends_at_s, Orbital.Foundation.Epoch.to_seconds(List.last(states).epoch))

    if start > stop,
      do: {:ok, [], [], 0},
      else:
        WindowRefinement.run(
          samples,
          &sample_at(asset, request, session, &1, refinement),
          start,
          stop,
          gap,
          refinement
        )
  end

  defp sample_at(asset, request, session, t, refinement) do
    start = Orbital.Foundation.Epoch.to_seconds(hd(asset.trajectory.states).epoch)
    before = t - refinement.tracking_lookback_s

    with {:ok, state} <- sampled_state(asset, t, refinement),
         {:ok, prior} <-
           if(before >= start, do: sampled_state(asset, before, refinement), else: {:ok, nil}) do
      evaluate_result(request.model, session, state, prior)
    end
  end

  defp sampled_state(asset, t, nil), do: SiteService.interpolate(asset, t)

  defp sampled_state(asset, t, refinement) do
    first = hd(asset.trajectory.states)

    case refinement.state_at.(asset, t) do
      {:ok, %StateVector{} = state} ->
        Arguments.vector!(state.position_km, "sampled position")
        Arguments.vector!(state.velocity_km_s, "sampled velocity")

        unless Orbital.Foundation.Epoch.to_seconds(state.epoch) == t and
                 state.epoch.scale == first.epoch.scale and
                 Frame.compatible?(state.frame, first.frame),
               do:
                 raise(
                   ArgumentError,
                   "state sampler must preserve requested epoch, frame and scale"
                 )

        {:ok, state}

      {:error, reason} ->
        {:error, reason}

      _ ->
        {:error, :invalid_state_sampler_result}
    end
  end

  defp evaluate_result(model, session, state, previous) do
    Budget.charge!("endpoint")

    case model.evaluate(state, previous, session) do
      {:ok, %Evaluation{} = result} ->
        result = Evaluation.new!(result.checks, result.metrics)

        {:ok,
         %{
           "epoch_s" => Orbital.Foundation.Epoch.to_seconds(state.epoch),
           "feasible" => Evaluation.feasible?(result),
           "checks" => result.checks,
           "metrics" => result.metrics
         }}

      {:error, reason} ->
        {:error, reason}

      _ ->
        {:error, :invalid_model_evaluation}
    end
  end

  defp windows(samples, gap) do
    {finished, current} =
      Enum.reduce(samples, {[], []}, fn sample, {finished, current} ->
        cond do
          not sample["feasible"] -> {finish(current, finished), []}
          current == [] -> {finished, [sample]}
          sample["epoch_s"] - hd(current)["epoch_s"] <= gap -> {finished, [sample | current]}
          true -> {finish(current, finished), [sample]}
        end
      end)

    finish(current, finished) |> Enum.reverse()
  end

  defp finish([], finished), do: finished
  defp finish(current, finished), do: [Enum.reverse(current) | finished]

  defp request_reasons(reports, decisions, count, skipped?) do
    if count == 0 do
      statuses = Enum.map(reports, & &1["status"])

      rejected =
        for report <- reports,
            e = report["opportunity_evidence"],
            is_map(e),
            w <- Map.get(e, "windows", []),
            w["status"] == "rejected",
            do: w["reason"]

      (statuses ++ rejected) |> Enum.uniq() |> Enum.sort()
    else
      reasons = Enum.map(decisions, & &1["reason"])

      reasons =
        if skipped?,
          do: ["outside_shared_demand_route" | reasons],
          else: reasons

      reasons |> Enum.uniq() |> Enum.sort()
    end
  end
end
