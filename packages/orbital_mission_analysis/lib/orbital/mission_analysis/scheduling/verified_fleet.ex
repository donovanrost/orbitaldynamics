defmodule Orbital.MissionAnalysis.Scheduling.VerifiedFleet do
  @moduledoc false
  alias Orbital.Foundation.Arguments
  alias Orbital.MissionAnalysis.{Budget, DiscoveryBatch, Admission}
  alias Orbital.MissionAnalysis.Scheduling.SharedDemand

  def run(
        groups,
        assets,
        requests,
        template,
        project,
        attitude,
        scene,
        options,
        envelope,
        nodes,
        evaluate
      ) do
    sites = options.sites

    Enum.each(sites, fn {id, s} ->
      Arguments.id!(id)
      Arguments.number!(s["priority"], "site priority", 0, 1.0e15)
      Arguments.number!(s["demand_s"], "site demand", 0, 1.0e12)
    end)

    Arguments.number!(options.site_change_s, "site change time", 0, 1.0e12)
    by_request = Map.new(requests, &{&1.id, &1.subject.id})
    Enum.each(by_request, fn {_, site} -> Map.fetch!(sites, site) end)
    assets = List.to_tuple(assets)

    initial = %{
      remaining: sites,
      bookings: [],
      diagnostics: [],
      cumulative: 0,
      peak: 0,
      grid: 0,
      batches: 0,
      windows: 0,
      stale: 0,
      losses: 0,
      work_us: 0,
      wasted_us: 0,
      audit_us: 0,
      audits: 0,
      audit_latency_us: 0,
      output_bytes: 0,
      scheduling_us: 0,
      commit_us: 0,
      wait_us: 0,
      stages: %{}
    }

    Budget.with_fleet_counters(envelope, attitude, nodes, fn counter ->
      {:ok, supervisor} = Task.Supervisor.start_link()

      try do
        plan = fn job, snapshot, proofs ->
          counter = if job.early_replan, do: {:early_replan, counter}, else: counter

          replay = fn ->
            {sample, screen, limb} = job.shard.()
            policy = %{template | state_at: sample, reference_screen: screen, limb_lookup: limb}

            sessions =
              Map.new(job.sessions, fn {k, s} -> {k, DiscoveryBatch.restore_session(s, scene)} end)

            Budget.with_worker_counters(counter, fn ->
              Orbital.Astro.Environment.Provider.with_epoch_cache(scene, fn ->
                {result, stages} =
                  Budget.with_stage_times(fn ->
                    evaluate.(
                      job.asset,
                      job.windows,
                      sessions,
                      job.attitude,
                      policy,
                      options
                      |> Map.put(:sites, snapshot)
                      |> Map.put(:route_proofs, proofs)
                      |> Map.put(:obsolete, job.obsolete)
                      |> Map.put(:audit_bookings, job[:audit_bookings])
                    )
                  end)

                compact_result(result, job, by_request, stages)
              end)
            end)
          end

          local = fn -> with_path_binaries(template, replay) end

          {elapsed, {result, losses}} =
            :timer.tc(fn ->
              case DiscoveryBatch.on_node(job.target, local) do
                {:error, {:discovery_node_failure, _, _}} -> {local.(), 1}
                result -> {result, 0}
              end
            end)

          {result, elapsed, losses}
        end

        build = fn batches, i ->
          asset = Orbital.MissionAnalysis.Asset.Source.fetch!(elem(assets, i))
          target = Enum.at(nodes, rem(i, length(nodes)))

          build_job(
            batches,
            asset,
            target,
            project.(asset, target),
            project_policy(attitude, asset.id),
            by_request
          )
        end

        pool = %{
          state: initial,
          supervisor: supervisor,
          active: %{},
          ready: %{},
          jobs: %{},
          head: 0,
          publish: 0,
          backlog: 0,
          peak_backlog: 0,
          blocked_us: 0,
          idle_us: 0,
          starved_us: 0,
          retained: 0,
          partial: [],
          partial_bytes: 0,
          peak_jobs: 0,
          peak_active: 0,
          peak_asset: 0,
          full_since: nil,
          full_us: 0,
          waits: %{},
          asset_times: [],
          started: nil,
          last_ingest: nil,
          coordinator_us: 0
        }

        ctx = %{
          supervisor: supervisor,
          plan: plan,
          build: build,
          envelope: envelope,
          capacity:
            if(envelope.workers == 1, do: 1, else: envelope.workers * envelope.prefetch_batches)
        }

        pool =
          Enum.reduce(groups, pool, fn batch, pool ->
            start = now_us()

            starved =
              if pool.started && not Map.has_key?(pool.jobs, pool.head),
                do: start - pool.last_ingest,
                else: 0

            pool = ingest(pool, batch, ctx)
            finish = now_us()

            %{
              pool
              | coordinator_us: pool.coordinator_us + finish - start,
                last_ingest: finish,
                starved_us: pool.starved_us + starved
            }
          end)

        {elapsed, pool} =
          :timer.tc(fn ->
            drain_until(pool, ctx, fn p -> if map_size(p.jobs) > 0, do: "final_drain" end)
          end)

        if pool.partial != [], do: raise("incomplete scheduling asset")
        wall = if pool.started, do: now_us() - pool.started, else: 0
        {:bounded_schedule, report, stats} = finish(%{pool.state | scheduling_us: wall}, sites)

        {:bounded_schedule, report,
         Map.merge(stats, %{
           "scheduling_coordinator_ms" => (pool.coordinator_us + elapsed) / 1000,
           "peak_uncommitted_assets" => pool.peak_jobs,
           "uncommitted_asset_limit" => ctx.capacity,
           "peak_active_workers" => pool.peak_active,
           "window_full_ms" => pool.full_us / 1000,
           "wait_ms_by_reason" => Map.new(pool.waits, fn {k, v} -> {k, v / 1000} end),
           "asset_planning_times" => Enum.reverse(pool.asset_times),
           "peak_asset_retained_bytes" => pool.peak_asset,
           "peak_audit_backlog" => pool.peak_backlog,
           "head_blocked_ms" => pool.blocked_us / 1000,
           "blocked_idle_worker_ms" => pool.idle_us / 1000,
           "upstream_starvation_ms" => pool.starved_us / 1000,
           "useful_worker_occupancy" =>
             if(wall > 0,
               do: (pool.state.work_us - pool.state.wasted_us) / (wall * envelope.workers),
               else: 0.0
             ),
           "scheduling_worker_occupancy" =>
             if(wall > 0, do: pool.state.work_us / (wall * envelope.workers), else: 0.0)
         })}
      catch
        {:fleet_error, error} -> error
      after
        # A streamed admission error can unwind the reducer while replies are in flight.
        # Shutdown also removes each task's result and monitor from the caller's mailbox.
        for {_, task} <- Process.delete({__MODULE__, supervisor}) || %{} do
          Task.shutdown(task, :brutal_kill)
        end

        Supervisor.stop(supervisor)
      end
    end)
  end

  # A worker can retain about 1 MiB of binary data across the entire
  # replay (trajectory, packed anchors and moving bounds). If that exceeds
  # the old binary heap threshold, minor collections keep becoming full
  # sweeps. Allow room for the live set and temporary chunks. This is a
  # collection threshold in words, not a heap allocation or admission limit.
  defp with_path_binaries(%{path_batch: nil, moving_limb: false}, replay), do: replay.()

  defp with_path_binaries(_, replay) do
    {:garbage_collection, settings} = Process.info(self(), :garbage_collection)
    previous = settings[:min_bin_vheap_size]

    Process.flag(
      :min_bin_vheap_size,
      max(previous, div(2 * 1024 * 1024, :erlang.system_info(:wordsize)))
    )

    try do
      replay.()
    after
      Process.flag(:min_bin_vheap_size, previous)
    end
  end

  defp build_job(batches, asset, target, shard, attitude, by_request) do
    {windows, sessions, bytes, grid} =
      Enum.reduce(batches, {[], %{}, 0, 0}, fn {_, _, rows, s, b, g}, {ws, ss, r, work} ->
        {[Enum.flat_map(rows, & &1["opportunities"]) | ws], Map.merge(ss, s), r + b, work + g}
      end)

    windows = windows |> Enum.reverse() |> Enum.concat()

    %{
      asset: asset,
      target: target,
      shard: shard,
      attitude: attitude,
      windows: windows,
      window_count: length(windows),
      sessions: sessions,
      ids: windows |> Enum.map(&Map.fetch!(by_request, &1["request_id"])) |> Enum.uniq(),
      bytes: bytes,
      grid: grid
    }
  end

  defp now_us, do: System.monotonic_time(:microsecond)

  defp ingest(pool, {last?, index, _, _, bytes, _} = batch, ctx) do
    pool = poll(pool) |> advance(ctx)
    partial_bytes = pool.partial_bytes + bytes
    limit = ctx.envelope.retained_bytes
    Admission.check!(:retained_bytes, :mission, :bytes, partial_bytes, limit, :discovery)

    pool =
      drain_until(pool, ctx, fn p ->
        cond do
          map_size(p.jobs) >= ctx.capacity -> "uncommitted_asset_limit"
          p.retained + bytes > limit -> "retained_bytes"
          true -> nil
        end
      end)

    retained = pool.retained + bytes

    state = %{
      pool.state
      | batches: pool.state.batches + 1,
        cumulative: pool.state.cumulative + bytes,
        peak: max(pool.state.peak, retained)
    }

    pool = %{
      pool
      | state: state,
        full_since: pool.full_since || if(map_size(pool.jobs) + 1 == ctx.capacity, do: now_us()),
        partial: [batch | pool.partial],
        partial_bytes: partial_bytes,
        retained: retained,
        peak_asset: max(pool.peak_asset, partial_bytes),
        peak_jobs: max(pool.peak_jobs, map_size(pool.jobs) + 1)
    }

    if last? do
      pool =
        drain_until(pool, ctx, fn p ->
          if map_size(p.active) >= ctx.envelope.workers, do: "worker_slots"
        end)

      job = ctx.build.(Enum.reverse(pool.partial), index)
      snapshot = Map.take(pool.state.remaining, job.ids)
      start = now_us()

      entry = %{
        job: job,
        snapshot: snapshot,
        start: start,
        phase: :proposal,
        prior_us: 0,
        losses: 0,
        stale: false,
        speculative: %{}
      }

      pool = %{pool | partial: [], partial_bytes: 0, started: pool.started || start}
      dispatch(pool, ctx, index, entry, %{})
    else
      pool
    end
  end

  defp dispatch(pool, ctx, index, entry, proofs) do
    obsolete = if index > pool.head and entry.job.target == node(), do: :atomics.new(1, [])
    entry = Map.put(entry, :obsolete, obsolete)
    job = Map.merge(entry.job, %{early_replan: entry.phase == :lookahead, obsolete: obsolete})
    task = start_plan(ctx.supervisor, ctx.plan, job, entry.snapshot, proofs)
    registry = {__MODULE__, pool.supervisor}
    Process.put(registry, Map.put(Process.get(registry, %{}), task.ref, task))
    active = Map.put(pool.active, task.ref, index)

    %{
      pool
      | jobs: Map.put(pool.jobs, index, entry),
        active: active,
        peak_active: max(map_size(active), pool.peak_active)
    }
  end

  defp drain_until(pool, ctx, blocked) do
    pool = advance(pool, ctx)

    if reason = blocked.(pool) do
      pool = start_audits(pool, ctx)
      waiting = Enum.any?(pool.ready, fn {index, _} -> index > pool.head end)
      idle = ctx.envelope.workers - map_size(pool.active)
      start = now_us()
      pool = receive_result(pool, :infinity)
      elapsed = now_us() - start

      pool =
        if waiting,
          do: %{
            pool
            | blocked_us: pool.blocked_us + elapsed,
              idle_us: pool.idle_us + idle * elapsed
          },
          else: pool

      waits = Map.update(pool.waits, reason, elapsed, &(&1 + elapsed))
      drain_until(%{pool | waits: waits}, ctx, blocked)
    else
      pool
    end
  end

  defp poll(pool) do
    next = receive_result(pool, 0)
    if map_size(next.active) == map_size(pool.active), do: next, else: poll(next)
  end

  defp receive_result(%{active: active} = pool, timeout) do
    started = now_us()

    receive do
      {ref, reply} when is_map_key(active, ref) ->
        Process.demonitor(ref, [:flush])
        collect(pool, ref, {:ok, reply}, started)

      {:DOWN, ref, :process, _, reason} when is_map_key(active, ref) ->
        collect(pool, ref, {:exit, reason}, started)
    after
      timeout -> pool
    end
  end

  defp collect(pool, ref, reply, started) do
    registry = {__MODULE__, pool.supervisor}
    Process.put(registry, Map.delete(Process.get(registry), ref))
    {index, active} = Map.pop!(pool.active, ref)
    now = now_us()
    entry = Map.fetch!(pool.jobs, index)

    pool =
      if entry.phase in [:audit, :audit_retry] and match?({:ok, _}, reply) do
        latency = pool.state.audit_latency_us + now - entry.debited
        %{pool | backlog: pool.backlog - 1, state: %{pool.state | audit_latency_us: latency}}
      else
        pool
      end

    state = %{pool.state | wait_us: pool.state.wait_us + now - started}
    %{pool | active: active, ready: Map.put(pool.ready, index, reply), state: state}
  end

  # The ledger cursor can move past pending audits. The publication cursor waits
  # for every earlier result, including failures, in the original asset order.
  defp advance(pool, ctx) do
    pool = pool |> publish_ready(ctx) |> debit_ready(ctx) |> publish_ready(ctx)

    pool.ready
    |> Map.keys()
    |> Enum.sort()
    |> Enum.reduce_while(pool, fn index, pool ->
      if map_size(pool.active) >= ctx.envelope.workers do
        {:halt, pool}
      else
        with true <- index > pool.head,
             %{phase: :proposal} = entry <- pool.jobs[index],
             {:ok, {{status, _, _, _, _}, _, _}} = reply when status in [:ok, :obsolete] <-
               pool.ready[index],
             fresh = Map.take(pool.state.remaining, entry.job.ids),
             true <- fresh != entry.snapshot,
             {:dispatch, next, proofs} <- head_action(reply, entry, fresh) do
          pool = %{pool | ready: Map.delete(pool.ready, index)}
          {:cont, dispatch(pool, ctx, index, %{next | phase: :lookahead}, proofs)}
        else
          _ -> {:cont, pool}
        end
      end
    end)
  end

  defp debit_ready(pool, ctx) do
    case Map.pop(pool.ready, pool.head) do
      {nil, _} ->
        pool

      {reply, ready} ->
        entry = Map.fetch!(pool.jobs, pool.head)
        fresh = Map.take(pool.state.remaining, entry.job.ids)

        case head_action(reply, entry, fresh) do
          {:dispatch, next, proofs} when map_size(pool.active) < ctx.envelope.workers ->
            dispatch(%{pool | ready: ready}, ctx, pool.head, next, proofs)

          {:dispatch, _, _} ->
            pool

          {:commit, bookings, diag, times, us, losses, audit?} ->
            {elapsed, state} = :timer.tc(fn -> debit(pool.state, bookings) end)

            state = %{
              state
              | commit_us: state.commit_us + elapsed,
                wasted_us: state.wasted_us + entry.prior_us
            }

            signal_obsolete(pool, state.remaining)
            job = if audit?, do: audit_job(entry.job, bookings), else: entry.job

            pending = %{
              job: job,
              start: entry.start,
              stale: entry.stale,
              snapshot: %{},
              phase: if(audit?, do: :queued, else: :complete),
              debited: now_us(),
              result: {bookings, diag, times, us, losses}
            }

            backlog = pool.backlog + if(audit?, do: 1, else: 0)

            pool = %{
              pool
              | head: pool.head + 1,
                ready: ready,
                state: state,
                jobs: Map.put(pool.jobs, pool.head, pending),
                backlog: backlog,
                peak_backlog: max(pool.peak_backlog, backlog),
                retained: pool.retained - entry.job.bytes + job.bytes
            }

            debit_ready(pool, ctx)

          {:error, {:admission_rejected, _}} = error ->
            throw({:fleet_error, error})

          failure ->
            fail_in_order(pool, ctx, failure)
        end
    end
  end

  # A debit only reduces demand. Once any candidate site's balance changes
  # this attempt cannot commit. Never interrupt a paid trial or a winner audit.
  defp signal_obsolete(pool, remaining) do
    for {_, index} <- pool.active,
        %{obsolete: flag, snapshot: snapshot} when not is_nil(flag) <- [pool.jobs[index]],
        Enum.any?(snapshot, fn {site, spec} -> remaining[site] != spec end) do
      :atomics.put(flag, 1, 1)
    end
  end

  # Freeze the debit cursor and stop pulling discovery batches. Only the
  # already debited prefix can supersede this failure, including on retry.
  defp fail_in_order(pool, ctx, failure) do
    pool = publish_ready(pool, ctx)

    if pool.publish == pool.head do
      case failure do
        {:raised, e, stack} -> reraise(e, stack)
        error -> throw({:fleet_error, error})
      end
    else
      pool |> start_audits(ctx) |> receive_result(:infinity) |> fail_in_order(ctx, failure)
    end
  end

  defp audit_job(job, bookings) do
    ids = MapSet.new(bookings, & &1["opportunity_id"])
    windows = Enum.filter(job.windows, &MapSet.member?(ids, &1["id"]))
    sessions = Map.take(job.sessions, Enum.map(bookings, &{job.asset.id, &1["request_id"]}))
    bytes = min(job.bytes, :erlang.external_size({windows, sessions}))

    %{job | windows: windows, sessions: sessions, ids: [], bytes: bytes}
    |> Map.put(:audit_bookings, bookings)
  end

  # Reserve slots for incoming proposals until blocked. Discovery kept the
  # head supplied throughout the measured fleet days.
  defp start_audits(pool, ctx) do
    pool.jobs
    |> Enum.filter(fn {_, entry} -> entry.phase == :queued end)
    |> Enum.sort_by(&elem(&1, 0))
    |> Enum.take(ctx.envelope.workers - map_size(pool.active))
    |> Enum.reduce(pool, fn {index, entry}, pool ->
      dispatch(pool, ctx, index, %{entry | phase: :audit}, %{})
    end)
  end

  defp publish_ready(%{publish: index, head: index} = pool, _ctx), do: pool

  defp publish_ready(pool, ctx) do
    entry = Map.fetch!(pool.jobs, pool.publish)

    case {entry.phase, Map.pop(pool.ready, pool.publish)} do
      {:complete, _} ->
        publish_result(pool, ctx, entry, entry.result)

      {_, {nil, _}} ->
        pool

      {:audit, {{:exit, _}, ready}} when map_size(pool.active) < ctx.envelope.workers ->
        job = %{entry.job | target: node()}

        dispatch(
          %{pool | ready: ready},
          ctx,
          pool.publish,
          %{entry | phase: :audit_retry, job: job},
          %{}
        )

      {:audit, {{:exit, _}, _}} ->
        pool

      {:audit_retry, {{:exit, reason}, _}} ->
        throw({:fleet_error, {:error, {:scheduling_worker_failed, entry.job.asset.id, reason}}})

      {_, {{:ok, {:raised, e, stack}}, _}} ->
        reraise(e, stack)

      {_, {{:ok, {{:ok, audited, physical, stages, _}, audit_us, lost}}, ready}} ->
        {bookings, diag, times, us, losses} = entry.result

        unless debit_keys(bookings) === debit_keys(audited) do
          throw({:fleet_error, {:error, {:audit_debit_mismatch, entry.job.asset.id}}})
        end

        state = %{
          pool.state
          | audit_us: pool.state.audit_us + audit_us,
            audits: pool.state.audits + 1
        }

        pool = %{pool | state: state, ready: ready}
        times = Map.merge(times, stages, fn _, x, y -> x + y end)
        losses = losses + lost + if(entry.phase == :audit_retry, do: 1, else: 0)
        physical = Map.delete(physical, "opportunity_count")

        publish_result(
          pool,
          ctx,
          entry,
          {audited, Map.merge(diag, physical), times, us + audit_us, losses}
        )

      {_, {{:ok, {error, _, _}}, _}} ->
        throw({:fleet_error, error})
    end
  end

  defp debit_keys(bookings) do
    Enum.map(bookings, &Map.take(&1, ~w(opportunity_id site_id starts_at_s ends_at_s)))
  end

  defp publish_result(pool, ctx, entry, {bookings, diag, times, us, losses}) do
    state =
      publish(pool.state, entry.job, bookings, diag, times, us, losses, entry.stale, ctx.envelope)

    full_us = pool.full_us + if(pool.full_since, do: now_us() - pool.full_since, else: 0)

    timing = %{
      "asset_id" => entry.job.asset.id,
      "start_offset_ms" => (entry.start - pool.started) / 1000,
      "worker_ms" => us / 1000
    }

    pool = %{
      pool
      | jobs: Map.delete(pool.jobs, pool.publish),
        publish: pool.publish + 1,
        full_us: full_us,
        full_since: nil,
        retained: pool.retained - entry.job.bytes,
        state: state,
        asset_times: [timing | pool.asset_times]
    }

    publish_ready(pool, ctx)
  end

  defp head_action({:ok, {{:early_replan, result, calls}, us, losses}}, entry, fresh) do
    speculative =
      Map.merge(entry.speculative, %{
        "early_replans" => 1,
        "stale_early_replans" => if(entry.snapshot != fresh, do: 1, else: 0),
        "early_replan_ms" => us / 1000,
        "early_replan_callbacks" => calls
      })

    entry = %{entry | speculative: speculative}

    case result do
      {:raised, %Admission.Rejection{} = e, stack} ->
        reraise(e, stack)

      {:error, {:admission_rejected, _}} = error ->
        error

      {status, _, _, _, _} when status in [:ok, :obsolete] ->
        head_action({:ok, {result, us, losses}}, entry, fresh)

      _ when entry.snapshot != fresh ->
        retry_failure(entry, fresh, us, losses)

      error ->
        error
    end
  end

  defp head_action({:ok, {:raised, %Admission.Rejection{} = e, stack}}, _, _),
    do: reraise(e, stack)

  defp head_action({:ok, {:raised, _, _}}, entry, fresh) when entry.snapshot != fresh,
    do: retry_failure(entry, fresh, 0, 0)

  defp head_action({:ok, {:raised, _, _} = failure}, _, _), do: failure

  defp head_action({:exit, reason}, %{phase: :recovered} = entry, _),
    do: {:error, {:scheduling_worker_failed, entry.job.asset.id, reason}}

  defp head_action({:exit, _}, entry, fresh) do
    next = %{
      entry
      | phase: :recovered,
        snapshot: fresh,
        losses: entry.losses + 1,
        stale: entry.stale or entry.snapshot != fresh,
        job: %{entry.job | target: node()}
    }

    {:dispatch, next, %{}}
  end

  defp head_action({:ok, {{status, b, d, times, {proofs, audit?}}, us, losses}}, entry, fresh)
       when status == :ok or (status == :obsolete and entry.snapshot != fresh) do
    if entry.snapshot != fresh do
      speculative = Map.new(times, fn {k, v} -> {"speculative_" <> k, v} end)

      speculative = Map.merge(entry.speculative, speculative, fn _, a, b -> a + b end)

      next = %{
        entry
        | phase: :fresh,
          stale: true,
          snapshot: fresh,
          prior_us: entry.prior_us + us,
          losses: entry.losses + losses,
          speculative: speculative
      }

      {:dispatch, next, proofs}
    else
      times =
        if entry.stale,
          do: Map.merge(times, entry.speculative) |> Map.put("stale_rerun_ms", us / 1000),
          else: times

      {:commit, b, d, times, us + entry.prior_us, losses + entry.losses, audit?}
    end
  end

  defp head_action({:ok, {{:error, {:admission_rejected, _}} = error, _, _}}, _, _), do: error

  defp head_action({:ok, {_, us, losses}}, entry, fresh) when entry.snapshot != fresh,
    do: retry_failure(entry, fresh, us, losses)

  defp head_action({:ok, {error, _, _}}, _, _), do: error

  defp retry_failure(entry, fresh, us, losses) do
    {:dispatch,
     %{
       entry
       | snapshot: fresh,
         phase: :fresh,
         stale: true,
         prior_us: entry.prior_us + us,
         losses: entry.losses + losses
     }, %{}}
  end

  # Keep the coordinator's discovery and build closures out of worker heaps.
  defp start_plan(supervisor, plan, job, snapshot, proofs) do
    Task.Supervisor.async_nolink(supervisor, fn -> guarded_plan(plan, job, snapshot, proofs) end)
  end

  defp guarded_plan(plan, job, snapshot, proofs) do
    started = now_us()

    try do
      plan.(job, snapshot, proofs)
    rescue
      e ->
        failure = {:raised, e, __STACKTRACE__}

        # Evaluation errors carry the worker counter. Setup can fail before
        # that counter opens, but still consumes time on the early attempt.
        if job.early_replan,
          do: {{:early_replan, failure, 0}, now_us() - started, 0},
          else: failure
    end
  end

  defp compact_result({:ok, activities, _, _, att, report}, job, by_request, stages) do
    bookings =
      Enum.map(activities, fn a ->
        a
        |> Map.take(
          ~w(id opportunity_id request_id asset_id starts_at_s ends_at_s endpoint_evaluation_count)
        )
        |> Map.put("site_id", Map.fetch!(by_request, a["request_id"]))
      end)

    resource =
      case att["resource_feasibility"] do
        %{"assets" => rows} -> rows[job.asset.id]
        _ -> %{"status" => "not_enabled"}
      end

    {proofs, report} = Map.pop(report, :route_proofs, %{})
    {audit?, report} = Map.pop(report, :audit_required, false)
    {times, report} = Map.pop(report, "timings_ms", %{})

    diag =
      report
      |> Map.drop(~w(demand strategy trials verification_reused verification_performed))
      |> Map.merge(%{
        "asset_id" => job.asset.id,
        "physical_sha256" => att["physical_sha256"],
        "opportunity_count" => length(job.windows),
        "resource_status" => resource["status"],
        "path_status" => att["path_status"],
        "resources" =>
          Enum.map(
            Orbital.MissionAnalysis.ReportData.encode(resource["models"] || []),
            &Map.take(&1, ~w(id status state_comparison resolution_status))
          )
      })

    diag =
      case get_in(att, ["standby_certificates", job.asset.id]) do
        nil -> diag
        proof -> Map.put(diag, "standby_certificate", proof)
      end

    calls = %{
      "attitude_evaluations" => att["model_evaluation_count"] || 0,
      "path_evaluations" =>
        if(is_map(att["path_constraints"]),
          do: att["path_constraints"]["rule_evaluation_count"],
          else: 0
        ),
      "resource_evaluations" =>
        if(is_map(att["resource_feasibility"]),
          do: att["resource_feasibility"]["model_evaluation_count"],
          else: 0
        )
    }

    stages =
      if job[:audit_bookings] do
        Map.new(stages, fn
          {"sampled_path_" <> _ = name, v} -> {"audit_" <> name, v}
          entry -> entry
        end)
      else
        stages
      end

    stages =
      if job.early_replan,
        do: Map.put(stages, "lookahead_verification_ms", times["verification"] || 0),
        else: stages

    counts = Map.take(report, ~w(verification_reused verification_performed))

    {:ok, bookings, diag, times |> Map.merge(counts) |> Map.merge(stages) |> Map.merge(calls),
     {proofs, audit?}}
  end

  defp compact_result({:obsolete, proofs, times}, job, _, stages) do
    stages =
      if job.early_replan,
        do: Map.put(stages, "lookahead_verification_ms", times["verification"]),
        else: stages

    {:obsolete, nil, nil, Map.merge(times, stages), {proofs, false}}
  end

  defp compact_result(error, _, _, _), do: error

  defp debit(state, bookings) do
    remaining =
      Enum.reduce(bookings, state.remaining, fn b, specs ->
        update_in(
          specs,
          [b["site_id"], "demand_s"],
          &max(0, &1 - (b["ends_at_s"] - b["starts_at_s"]))
        )
      end)

    %{state | remaining: remaining}
  end

  defp publish(state, job, bookings, diag, times, us, losses, stale, envelope) do
    bytes = state.output_bytes + :erlang.external_size({bookings, diag})
    Admission.check!(:output_bytes, :mission, :bytes, bytes, envelope.output_bytes, :output)

    %{
      state
      | bookings: Enum.reverse(bookings, state.bookings),
        diagnostics: [diag | state.diagnostics],
        stale: state.stale + if(stale, do: 1, else: 0),
        losses: state.losses + losses,
        work_us: state.work_us + us,
        grid: state.grid + job.grid,
        windows: state.windows + job.window_count,
        output_bytes: bytes,
        stages: Map.merge(state.stages, times, fn _, a, b -> a + b end)
    }
  end

  defp finish(state, sites) do
    activities = Enum.reverse(state.bookings)

    bookings =
      Enum.map(
        activities,
        &%{
          "id" => &1["opportunity_id"],
          "site" => &1["site_id"],
          "start_s" => &1["starts_at_s"],
          "end_s" => &1["ends_at_s"]
        }
      )

    {:bounded_schedule,
     %{
       "format" => "verified_fleet_summary.v1",
       "activities" => activities,
       "demand" => SharedDemand.summary(bookings, sites),
       "relaxed_proposal_score" =>
         Enum.sum(Enum.map(state.diagnostics, &(&1["relaxed_proposal_score"] || 0))),
       "verified_score" => Enum.sum(Enum.map(state.diagnostics, &(&1["verified_score"] || 0))),
       "proposal_score_gap" =>
         Enum.sum(Enum.map(state.diagnostics, &(&1["proposal_score_gap"] || 0))),
       "assets" => Enum.reverse(state.diagnostics)
     },
     %{
       "peak_retained_bytes" => state.peak,
       "cumulative_retained_bytes" => state.cumulative,
       "committed_output_bytes" => state.output_bytes,
       "candidate_grid_samples" => state.grid,
       "discovery_batches" => state.batches,
       "opportunities" => state.windows,
       "stale_retries" => state.stale,
       "worker_loss_retries" => state.losses,
       "scheduling_wall_ms" => state.scheduling_us / 1000,
       "ordered_result_wait_ms" => state.wait_us / 1000,
       "ledger_commit_ms" => state.commit_us / 1000,
       "audit_worker_ms" => state.audit_us / 1000,
       "audit_count" => state.audits,
       "debit_to_audit_ms" => state.audit_latency_us / 1000,
       "wasted_worker_ms" => state.wasted_us / 1000,
       "committed_proposals" => length(state.diagnostics),
       "discarded_proposals" => state.stale + Map.get(state.stages, "stale_early_replans", 0),
       "scheduling_worker_ms" => state.work_us / 1000,
       "committed_attempt_timings_ms" => state.stages
     }}
  end

  defp project_policy(policy, id) do
    only = fn p -> if p, do: %{p | assets: Map.take(p.assets, [id])} end

    %{
      policy
      | assets: Map.take(policy.assets, [id]),
        resources: only.(policy.resources),
        path_constraints: only.(policy.path_constraints),
        horizon: %{policy.horizon | terminals: Map.take(policy.horizon.terminals, [id])}
    }
  end
end
