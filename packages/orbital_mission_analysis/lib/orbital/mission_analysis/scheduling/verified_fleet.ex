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
          local = fn ->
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
                      options |> Map.put(:sites, snapshot) |> Map.put(:route_proofs, proofs)
                    )
                  end)

                compact_result(result, job, by_request, stages)
              end)
            end)
          end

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
          asset = elem(assets, i)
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
          retained: 0,
          partial: [],
          partial_bytes: 0,
          peak_jobs: 0,
          peak_active: 0,
          peak_asset: 0,
          started: nil,
          coordinator_us: 0
        }

        ctx = %{
          supervisor: supervisor,
          plan: plan,
          build: build,
          envelope: envelope,
          capacity: envelope.workers * envelope.prefetch_batches
        }

        pool =
          Enum.reduce(groups, pool, fn batch, pool ->
            {elapsed, pool} = :timer.tc(fn -> ingest(pool, batch, ctx) end)
            %{pool | coordinator_us: pool.coordinator_us + elapsed}
          end)

        {elapsed, pool} = :timer.tc(fn -> drain_until(pool, ctx, &(map_size(&1.jobs) == 0)) end)
        if pool.partial != [], do: raise("incomplete scheduling asset")
        wall = if pool.started, do: now_us() - pool.started, else: 0
        {:bounded_schedule, report, stats} = finish(%{pool.state | scheduling_us: wall}, sites)

        {:bounded_schedule, report,
         Map.merge(stats, %{
           "scheduling_coordinator_ms" => (pool.coordinator_us + elapsed) / 1000,
           "peak_uncommitted_assets" => pool.peak_jobs,
           "uncommitted_asset_limit" => ctx.capacity,
           "peak_active_workers" => pool.peak_active,
           "peak_asset_retained_bytes" => pool.peak_asset,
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
      sessions: sessions,
      ids: windows |> Enum.map(&Map.fetch!(by_request, &1["request_id"])) |> Enum.uniq(),
      bytes: bytes,
      grid: grid
    }
  end

  defp now_us, do: System.monotonic_time(:microsecond)

  defp ingest(pool, {last?, index, _, _, bytes, _} = batch, ctx) do
    pool = poll(pool) |> commit_ready(ctx)
    partial_bytes = pool.partial_bytes + bytes
    limit = ctx.envelope.retained_bytes
    Admission.check!(:retained_bytes, :mission, :bytes, partial_bytes, limit, :discovery)

    pool =
      drain_until(pool, ctx, fn p ->
        map_size(p.jobs) < ctx.capacity and p.retained + bytes <= limit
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
        partial: [batch | pool.partial],
        partial_bytes: partial_bytes,
        retained: retained,
        peak_asset: max(pool.peak_asset, partial_bytes),
        peak_jobs: max(pool.peak_jobs, map_size(pool.jobs) + 1)
    }

    if last? do
      pool = drain_until(pool, ctx, &(map_size(&1.active) < ctx.envelope.workers))
      job = ctx.build.(Enum.reverse(pool.partial), index)
      snapshot = Map.take(pool.state.remaining, job.ids)

      task = start_plan(ctx.supervisor, ctx.plan, job, snapshot, %{})

      registry = {__MODULE__, pool.supervisor}
      Process.put(registry, Map.put(Process.get(registry, %{}), task.ref, task))
      active = Map.put(pool.active, task.ref, index)

      %{
        pool
        | jobs: Map.put(pool.jobs, index, {job, snapshot}),
          active: active,
          partial: [],
          partial_bytes: 0,
          peak_active: max(map_size(active), pool.peak_active),
          started: pool.started || now_us()
      }
    else
      pool
    end
  end

  defp drain_until(pool, ctx, done?) do
    pool = commit_ready(pool, ctx)
    if done?.(pool), do: pool, else: pool |> receive_result(:infinity) |> drain_until(ctx, done?)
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
    state = %{pool.state | wait_us: pool.state.wait_us + now_us() - started}
    %{pool | active: active, ready: Map.put(pool.ready, index, reply), state: state}
  end

  defp commit_ready(pool, ctx) do
    case Map.pop(pool.ready, pool.head) do
      {nil, _} ->
        pool

      {reply, ready} ->
        {{job, snapshot}, jobs} = Map.pop!(pool.jobs, pool.head)
        fresh = Map.take(pool.state.remaining, job.ids)
        stale = fresh != snapshot
        # An ordered retry also occupies one worker slot.
        pool =
          if (stale or elem(reply, 0) == :exit) and map_size(pool.active) >= ctx.envelope.workers,
            do: receive_result(%{pool | ready: ready}, :infinity),
            else: %{pool | ready: ready}

        retry = fn job, ledger, proofs -> retry(ctx, job, ledger, proofs) end
        {result, us, losses} = reconcile(reply, job, fresh, stale, retry)

        case result do
          {:ok, bookings, diag, times, _proofs} ->
            {elapsed, state} =
              :timer.tc(fn ->
                commit(pool.state, job, bookings, diag, times, us, losses, stale, ctx.envelope)
              end)

            state = %{state | commit_us: state.commit_us + elapsed}

            commit_ready(
              %{
                pool
                | state: state,
                  retained: pool.retained - job.bytes,
                  jobs: jobs,
                  head: pool.head + 1
              },
              ctx
            )

          error ->
            throw({:fleet_error, error})
        end
    end
  end

  defp retry(ctx, job, fresh, proofs) do
    start_plan(ctx.supervisor, ctx.plan, job, fresh, proofs)
    |> Task.yield(:infinity)
    |> case do
      {:ok, {:raised, e, stack}} -> reraise(e, stack)
      {:ok, result} -> result
      {:exit, reason} -> {{:error, {:scheduling_worker_failed, job.asset.id, reason}}, 0, 1}
    end
  end

  # Keep the coordinator's discovery and build closures out of worker heaps.
  defp start_plan(supervisor, plan, job, snapshot, proofs) do
    Task.Supervisor.async_nolink(supervisor, fn -> guarded_plan(plan, job, snapshot, proofs) end)
  end

  defp guarded_plan(plan, job, snapshot, proofs) do
    plan.(job, snapshot, proofs)
  rescue
    e -> {:raised, e, __STACKTRACE__}
  end

  defp reconcile({:ok, {:raised, e, stack}}, _, _, _, _), do: reraise(e, stack)

  defp reconcile({:exit, _}, job, fresh, _, plan) do
    {result, elapsed, losses} = plan.(%{job | target: node()}, fresh, %{})
    {result, elapsed, losses + 1}
  end

  defp reconcile({:ok, {result, us, losses}}, job, fresh, true, plan) do
    case result do
      {:ok, _, _, _, proofs} ->
        {rerun, elapsed, more} = plan.(job, fresh, proofs)

        rerun =
          case rerun do
            {:ok, b, d, t, m} ->
              {:ok, _, _, old, _} = result
              speculative = Map.new(old, fn {key, v} -> {"speculative_" <> key, v} end)

              {:ok, b, d, Map.merge(t, speculative) |> Map.put("stale_rerun_ms", elapsed / 1000),
               m}

            error ->
              error
          end

        {rerun, us + elapsed, losses + more}

      error ->
        {error, us, losses}
    end
  end

  defp reconcile({:ok, result}, _, _, false, _), do: result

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

    counts = Map.take(report, ~w(verification_reused verification_performed))

    {:ok, bookings, diag, times |> Map.merge(counts) |> Map.merge(stages) |> Map.merge(calls),
     proofs}
  end

  defp compact_result(error, _, _, _), do: error

  defp commit(state, job, bookings, diag, times, us, losses, stale, envelope) do
    remaining =
      Enum.reduce(bookings, state.remaining, fn b, specs ->
        update_in(
          specs,
          [b["site_id"], "demand_s"],
          &max(0, &1 - (b["ends_at_s"] - b["starts_at_s"]))
        )
      end)

    bytes = state.output_bytes + :erlang.external_size({bookings, diag})
    Admission.check!(:output_bytes, :mission, :bytes, bytes, envelope.output_bytes, :output)

    %{
      state
      | remaining: remaining,
        bookings: Enum.reverse(bookings, state.bookings),
        diagnostics: [diag | state.diagnostics],
        stale: state.stale + if(stale, do: 1, else: 0),
        losses: state.losses + losses,
        work_us: state.work_us + us,
        grid: state.grid + job.grid,
        windows: state.windows + length(job.windows),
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
