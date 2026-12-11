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
      wave_us: 0,
      commit_us: 0,
      wait_us: 0,
      stages: %{}
    }

    {:ok, supervisor} = Task.Supervisor.start_link()

    try do
      Budget.with_fleet_counters(envelope, attitude, fn counter ->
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

        Enum.reduce_while(groups, {:ok, initial}, fn wave, {:ok, state} ->
          jobs =
            wave
            |> Enum.chunk_by(&elem(&1, 1))
            |> Enum.map(fn batches ->
              {_, i, _, _, _, _} = hd(batches)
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
            end)

          bytes = Enum.sum(Enum.map(jobs, & &1.bytes))

          state = %{
            state
            | batches: state.batches + length(wave),
              cumulative: state.cumulative + bytes,
              peak: max(bytes, state.peak)
          }

          {wave_us, result} =
            :timer.tc(fn -> run_wave(jobs, state, supervisor, plan, envelope) end)

          case result do
            {:ok, next} -> {:cont, {:ok, %{next | wave_us: state.wave_us + wave_us}}}
            error -> {:halt, error}
          end
        end)
        |> case do
          {:ok, state} -> finish(state, sites)
          error -> error
        end
      end)
    after
      Supervisor.stop(supervisor)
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
      sessions: sessions,
      ids: windows |> Enum.map(&Map.fetch!(by_request, &1["request_id"])) |> Enum.uniq(),
      bytes: bytes,
      grid: grid
    }
  end

  defp run_wave(jobs, state, supervisor, plan, envelope) do
    snapshot = state.remaining

    retry = fn job, fresh, proofs ->
      supervisor
      |> Task.Supervisor.async_nolink(fn -> guarded_plan(plan, job, fresh, proofs) end)
      |> Task.yield(:infinity)
      |> case do
        {:ok, {:raised, e, stack}} -> reraise(e, stack)
        {:ok, result} -> result
        {:exit, reason} -> {{:error, {:scheduling_worker_failed, job.asset.id, reason}}, 0, 1}
      end
    end

    ready_at = System.monotonic_time(:microsecond)

    supervisor
    |> Task.Supervisor.async_stream_nolink(
      jobs,
      fn job -> guarded_plan(plan, job, Map.take(snapshot, job.ids), %{}) end,
      ordered: true,
      timeout: :infinity,
      max_concurrency: envelope.workers
    )
    |> Stream.zip(jobs)
    |> Enum.reduce_while({:ok, state, ready_at}, fn {reply, job}, {:ok, current, ready_at} ->
      wait = System.monotonic_time(:microsecond) - ready_at
      fresh = Map.take(current.remaining, job.ids)
      stale = fresh != Map.take(snapshot, job.ids)
      {result, us, losses} = reconcile(reply, job, fresh, stale, retry)

      case result do
        {:ok, bookings, diag, times, _proofs} ->
          {commit_us, next} =
            :timer.tc(fn ->
              commit(current, job, bookings, diag, times, us, losses, stale, envelope)
            end)

          {:cont,
           {:ok,
            %{next | commit_us: current.commit_us + commit_us, wait_us: current.wait_us + wait},
            System.monotonic_time(:microsecond)}}

        error ->
          {:halt, error}
      end
    end)
    |> case do
      {:ok, next, _} -> {:ok, next}
      error -> error
    end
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
       "scheduling_wall_ms" => state.wave_us / 1000,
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
