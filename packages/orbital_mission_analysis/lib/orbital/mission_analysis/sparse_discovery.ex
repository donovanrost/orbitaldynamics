defmodule Orbital.MissionAnalysis.SparseDiscovery do
  @moduledoc false
  alias Orbital.MissionAnalysis.SparseDiscovery.Worker
  alias Orbital.MissionAnalysis.OpportunityPartitions.Frontier
  alias Orbital.MissionAnalysis.{Admission, DiscoveryBatch, OpportunityPartitions, ReportData}

  def run(
        assets,
        requests,
        select,
        policy,
        scene,
        workers,
        sink,
        analyze,
        filter,
        nodes \\ [node()],
        schedule \\ nil,
        partitions \\ nil
      ) do
    template = %{
      policy
      | state_at: nil,
        reference_screen: nil,
        limb_lookup: nil,
        discovery_shard: nil
    }

    {sink, batch_size} =
      case sink do
        {:summary, size} -> {:summary, size}
        other -> {other, nil}
      end

    budget =
      case select do
        {:admit, _, _, %Admission{} = b, _} -> b
        {:admit, _, _, limit, peak} -> Admission.legacy(limit, workers, peak)
        _ -> nil
      end

    typed = if budget && budget.result_bytes, do: budget

    if typed && is_nil(schedule) && is_nil(partitions),
      do: raise(ArgumentError, "admitted discovery requires an opportunity partition store")

    premeasure? = typed != nil and filter == :identity and is_function(schedule)

    work = fn {asset, candidates, shard, index, plans} ->
      try do
        {sampler, lookup} = shard.()

        local =
          Map.put(%{template | state_at: sampler, reference_screen: lookup}, :pair_plans, plans)

        result =
          if is_function(analyze, 4) do
            credit = if typed, do: {typed.result_bytes, {:batch, asset.id, index}}
            analyze.(asset, candidates, local, credit)
          else
            case analyze.(asset, candidates, local) do
              {:ok, rows, sessions} ->
                {:ok, asset.id, rows, DiscoveryBatch.pack_sessions(sessions, scene), 0}

              error ->
                error
            end
          end

        case result do
          {:ok, _, _, _, _, _} = measured ->
            measured

          {:ok, id, rows, sessions, us} ->
            measurement = if premeasure?, do: :timer.tc(fn -> retained_size(rows, sessions) end)
            {:ok, id, rows, sessions, us, measurement}

          error ->
            error
        end
      rescue
        error in Admission.Rejection -> {:error, {:admission_rejected, error}}
        error -> {:raised, error, __STACKTRACE__}
      end
    end

    project = fn asset, worker ->
      ids = [asset.id]
      selection = if worker == node(), do: ids, else: {:portable, ids}
      policy.discovery_shard.(policy.state_at, policy.reference_screen, scene, selection)
    end

    results =
      case select do
        {:admit, selector, charge, _, _} ->
          admitted_results(
            assets,
            nodes,
            workers,
            project,
            template,
            selector,
            charge,
            budget,
            batch_size,
            work,
            cond do
              schedule -> :bounded
              partitions && partitions.frontier -> :overlap
              true -> :none
            end
          )

        select ->
          remote? = Enum.any?(nodes, &(&1 != node()))

          jobs =
            Stream.flat_map(assets, fn asset ->
              ids = [asset.id]
              selection = if remote?, do: {:portable, ids}, else: ids

              shard =
                policy.discovery_shard.(
                  policy.state_at,
                  policy.reference_screen,
                  scene,
                  selection
                )

              select.(asset)
              |> request_batches(asset, batch_size)
              |> Stream.map(&{asset, &1, shard, 0, %{}})
            end)

          jobs
          |> Stream.zip(Stream.cycle(nodes))
          |> Stream.chunk_every(workers)
          |> Stream.flat_map(&dispatch(&1, workers, work))
      end

    if schedule do
      asset_index = assets |> Enum.with_index() |> Map.new(fn {a, i} -> {a.id, i} end)

      groups =
        Stream.map(results, fn
          {:charged, {:ok, {:ok, id, rows, sessions, _, measurement, last?}}, cost, _, _} ->
            rows = if filter == :identity, do: rows, else: filter.(rows)

            retained =
              if measurement, do: elem(measurement, 1), else: retained_size(rows, sessions)

            {last?, Map.fetch!(asset_index, id), rows, sessions, retained, cost}

          {:charged, {:ok, {:error, reason}}, _, _, _} ->
            throw({:admission_failure, reason})

          {:charged, {:ok, {:raised, error, stack}}, _, _, _} ->
            reraise error, stack
        end)

      replay_shard = fn asset, target ->
        selection = if target == node(), do: [asset.id], else: {:portable, [asset.id]}

        policy.discovery_shard.(
          policy.state_at,
          policy.reference_screen,
          scene,
          {:replay, selection}
        )
      end

      schedule.(groups, template, replay_shard)
    else
      collect_results(results, requests, assets, filter, typed, sink, scene, partitions)
    end
  catch
    {:admission_failure, reason} -> {:error, reason}
  end

  defp collect_results(results, requests, assets, filter, typed, sink, scene, partitions) do
    initial = %{
      opportunities: [],
      partitions: partitions,
      sessions: %{},
      counts: %{},
      reasons: %{},
      evaluations: 0,
      grid: 0,
      batches: 0,
      busy_us: 0,
      estimate_us: 0,
      result_us: 0,
      native_results: 0,
      scanned_s: 0.0
    }

    request_count = length(requests)

    results
    |> Stream.map(fn
      {:charged, {:ok, {:ok, _, _, _, _, _, last?} = row}, cost, us, busy} ->
        {{:ok, Tuple.delete_at(row, 6)}, cost, us, busy, last?}

      {:charged, result, cost, us, busy} ->
        {result, cost, us, busy, false}

      result ->
        {result, 0, 0, 0, false}
    end)
    |> Enum.reduce_while({:ok, initial}, fn
      {{:ok, {:ok, id, rows, sessions, worker_us, native}}, cost, estimate_us, busy_us, last?},
      {:ok, acc} ->
        rows = if filter == :identity, do: rows, else: filter.(rows)

        acc = %{
          acc
          | grid: acc.grid + cost,
            batches: acc.batches + 1,
            busy_us: acc.busy_us + busy_us,
            result_us: acc.result_us + worker_us,
            native_results: acc.native_results + (native || 0),
            estimate_us: acc.estimate_us + estimate_us
        }

        case deliver(sink, id, rows, request_count - length(rows)) do
          :ok ->
            acc =
              if acc.partitions do
                %{
                  acc
                  | partitions: append(acc.partitions, id, rows, sessions, last?)
                }
              else
                acc
              end

            acc = Enum.reduce(rows, acc, &collect(&1, &2, sessions, scene))
            Worker.observe(rows, acc)
            {:cont, {:ok, acc}}

          {:error, why} ->
            {:halt, {:error, {:discovery_sink_failed, id, why}}}
        end

      {{:ok, {:error, _} = error}, _, _, _, _}, _ ->
        {:halt, error}

      {{:ok, {:raised, error, stack}}, _, _, _, _}, _ ->
        reraise error, stack

      {{:exit, reason}, _, _, _, _}, _ ->
        {:halt, {:error, {:discovery_worker_exit, reason}}}
    end)
    |> case do
      {:ok, acc} ->
        n = length(assets)
        excluded = Map.new(requests, &{&1.id, n - Map.get(acc.counts, &1.id, 0)})

        summary = %{
          "fine_scanned_pair_s" => acc.scanned_s,
          "evaluated_pairs" => Enum.sum(Map.values(acc.counts)),
          "indexed_exclusions" => Enum.sum(Map.values(excluded)),
          "excluded_by_request" => excluded,
          "opportunity_evaluation_count" => acc.evaluations
        }

        summary =
          if acc.partitions && acc.partitions.shared?,
            do: Map.put(summary, "native_batch_results", acc.native_results),
            else: summary

        reasons =
          Map.new(excluded, fn {id, omitted} ->
            values = Map.get(acc.reasons, id, MapSet.new())

            values =
              if omitted > 0, do: MapSet.put(values, "no_conservative_opportunity"), else: values

            {id, Enum.sort(values)}
          end)

        {:ok, [], acc.sessions,
         Frontier.finish(acc.partitions) || acc.opportunities |> Enum.reverse() |> Enum.concat(),
         if(typed,
           do:
             {summary, reasons,
              %{
                "candidate_grid_samples" => acc.grid,
                "discovery_batches" => acc.batches,
                "discovery_worker_busy_ms" => acc.busy_us / 1000,
                "admission_worker_result_ms" => acc.result_us / 1000,
                "admission_worker_estimate_ms" => acc.estimate_us / 1000
              }},
           else: {summary, reasons}
         )}

      error ->
        error
    end
  catch
    {:admission_failure, reason} -> {:error, reason}
  end

  defp append(store, id, rows, sessions, last?) do
    next = OpportunityPartitions.append(store, id, rows, sessions)
    if store.frontier, do: Frontier.append(next, id, store.eligible_count, last?), else: next
  end

  # Materialize only admission descriptors for one worker window. Search results
  # cross the worker boundary one admitted batch at a time, in request order.
  defp admitted_results(
         assets,
         nodes,
         workers,
         project,
         template,
         select,
         charge,
         budget,
         batch_size,
         work,
         boundaries
       ) do
    # Reserve in canonical asset/batch order. Only the input-side plans
    # (counts and timings) cross the process boundary before a grant.
    start = fn {asset, node} ->
      asset = Worker.prepare(fn -> Orbital.MissionAnalysis.Asset.Source.prepare!(asset) end)
      shard = project.(asset, node)

      Worker.start(node, fn ->
        {sampler, lookup} = shard.()
        local = %{template | state_at: sampler, reference_screen: lookup}
        plan? = match?({:grid, _}, batch_size) and Map.get(local, :search_backend) == :native

        {candidates, plans} =
          case select.(asset, Map.put(local, :plan_pairs, plan?)) do
            {candidates, plans} -> {candidates, plans}
            candidates -> {candidates, %{}}
          end

        local = Map.put(local, :pair_plans, plans)
        batches = admitted_batches(candidates, asset, batch_size, &charge.(asset, &1, local))

        last = length(batches) - 1

        {batches,
         fn batch, index ->
           row = work.({asset, batch, fn -> {sampler, lookup} end, index, plans})

           if boundaries != :none and elem(row, 0) == :ok,
             do: Tuple.insert_at(row, tuple_size(row), index == last),
             else: row
         end}
      end)
    end

    reserve = fn id, costs, mission ->
      {_, total} =
        costs
        |> Enum.with_index()
        |> Enum.reduce({0, mission}, fn {{cost, _}, index}, {asset_used, used} ->
          grid_check!(budget, :batch_work, {:batch, id, index}, cost)
          grid_check!(budget, :spacecraft_work, {:spacecraft, id}, asset_used + cost)
          grid_check!(budget, :mission_work, :mission, used + cost)
          {asset_used + cost, used + cost}
        end)

      total
    end

    Worker.stream(
      Enum.zip(assets, Stream.cycle(nodes)),
      workers,
      if(budget.result_bytes, do: budget.prefetch_batches, else: :all),
      start,
      reserve,
      buffer_results: boundaries != :bounded and match?({:grid, _}, batch_size)
    )
  end

  defp admitted_batches([], _, {:grid, _}, _), do: [{[], 0, 0}]

  defp admitted_batches(requests, _, {:grid, limit}, charge) do
    {us, batches} =
      :timer.tc(fn ->
        Enum.chunk_while(
          requests,
          {[], 0},
          fn request, {rows, used} ->
            cost = charge.([request])

            if rows != [] and used + cost > limit do
              {:cont, {Enum.reverse(rows), used}, {[request], cost}}
            else
              {:cont, {[request | rows], used + cost}}
            end
          end,
          fn {rows, used} -> {:cont, {Enum.reverse(rows), used}, {[], 0}} end
        )
      end)

    [{first, cost} | rest] = batches
    [{first, cost, us} | Enum.map(rest, fn {batch, work} -> {batch, work, 0} end)]
  end

  defp admitted_batches(requests, asset, size, charge) do
    requests
    |> request_batches(asset, size)
    |> Enum.map(fn batch ->
      {us, cost} = :timer.tc(fn -> charge.(batch) end)
      {batch, cost, us}
    end)
  end

  defp grid_check!(budget, key, scope, required) do
    limit = Map.fetch!(budget, key)

    if limit && required > limit && is_nil(budget.result_bytes) do
      message =
        case scope do
          {:batch, id, _} ->
            "sparse discovery asset #{id} batch needs #{required} grid samples; in-flight per-worker limit is #{limit}"

          {:spacecraft, id} ->
            "sparse discovery asset #{id} needs #{required} grid samples; spacecraft limit is #{limit}"

          :mission ->
            "sparse discovery needs at least #{required} grid samples; mission limit is #{limit}"
        end

      raise ArgumentError, message
    end

    Admission.check!(key, scope, :grid_samples, required, limit, :discovery)
  end

  defp retained_size(rows, sessions) do
    Enum.reduce(rows, 0, fn row, bytes ->
      case row["opportunities"] do
        [] ->
          bytes

        opportunities ->
          key = {row["asset_id"], row["request_id"]}
          bytes + :erlang.external_size({opportunities, key, Map.fetch!(sessions, key)})
      end
    end)
  end

  defp dispatch(jobs, workers, work) do
    Task.async_stream(
      jobs,
      fn {job, worker} ->
        DiscoveryBatch.on_node(worker, fn ->
          try do
            work.(job)
          rescue
            error -> {:raised, error, __STACKTRACE__}
          end
        end)
      end,
      max_concurrency: workers,
      ordered: true,
      timeout: :infinity
    )
  end

  # A summary worker owns the full pair audit until search completes. The
  # coordinator only consumes opportunities, rejected reasons and total work.
  def retain({:ok, row, session}, :summary) do
    evidence = row["opportunity_evidence"] || %{}

    rejected =
      for w <- evidence["windows"] || [],
          w["status"] == "rejected",
          uniq: true,
          do: Map.take(w, ["status", "reason"])

    row =
      row
      |> Map.take(~w(asset_id request_id opportunities status))
      |> Map.put("opportunity_evidence", %{
        "total_evaluation_count" => evidence["total_evaluation_count"] || 0,
        "fine_scanned_s" => evidence["fine_scanned_s"] || 0,
        "windows" => rejected
      })

    {:ok, row, if(row["opportunities"] != [], do: session)}
  end

  def retain(result, _sink), do: result

  @doc false
  def analyze_batch(asset, requests, scene, sink, credit, analyze) do
    # The payload is {asset_id, rows, packed_sessions}. Timing and transport
    # metadata belong to the control message. A nonempty
    # LIST_EXT adds a tag and four-byte length before the items and NIL tail.
    empty = if credit, do: :erlang.external_size({asset.id, [], %{}}), else: 0
    if credit, do: check_result!(empty, credit)

    Enum.reduce_while(requests, {[], %{}, empty, 0}, fn request, {rows, sessions, bytes, us} ->
      case retain(analyze.(request), sink) do
        {:ok, row, session} ->
          key = {asset.id, request.id}
          packed = DiscoveryBatch.pack_session(session, scene)

          {elapsed, size} =
            if credit do
              :timer.tc(fn ->
                # The temporary small tuple contributes its tag, arity and ETF version.
                next =
                  bytes + :erlang.external_size({row, key, packed}) - 3 +
                    if(rows == [], do: 5, else: 0)

                check_result!(next, credit)
                next
              end)
            else
              {0, 0}
            end

          {:cont, {[row | rows], Map.put(sessions, key, packed), size, us + elapsed}}

        {:error, reason} ->
          {:halt, {:error, {:model_error, asset.id, request.id, reason}}}
      end
    end)
    |> case do
      {:error, _} = error -> error
      {rows, sessions, _, us} -> {:ok, asset.id, Enum.reverse(rows), sessions, us}
    end
  end

  defp check_result!(bytes, {limit, scope}),
    do: Admission.check!(:result_bytes, scope, :bytes, bytes, limit, :discovery)

  @doc false
  def request_batches(requests, _asset, nil), do: [requests]
  def request_batches([], _asset, _size), do: [[]]
  def request_batches(requests, asset, size), do: Enum.chunk_every(requests, size.(asset))

  defp deliver(:summary, _, _, _), do: :ok

  defp deliver(sink, id, rows, count) do
    payload = %{
      "asset_id" => id,
      "analyses" => ReportData.encode(rows),
      "indexed_exclusions" => count
    }

    case sink.(payload) do
      :ok -> :ok
      {:error, _} = error -> error
      _ -> {:error, :invalid_acknowledgement}
    end
  end

  defp collect(row, acc, sessions, scene) do
    id = row["request_id"]
    key = {row["asset_id"], id}
    opportunities = row["opportunities"]

    reasons =
      for w <- get_in(row, ["opportunity_evidence", "windows"]) || [],
          w["status"] == "rejected",
          do: w["reason"]

    reasons = MapSet.new([row["status"] | reasons])

    retained =
      if acc.partitions || opportunities == [] do
        acc.sessions
      else
        session = DiscoveryBatch.restore_session(Map.fetch!(sessions, key), scene)
        Map.put(acc.sessions, key, session)
      end

    %{
      acc
      | opportunities:
          if(acc.partitions || opportunities == [],
            do: acc.opportunities,
            else: [opportunities | acc.opportunities]
          ),
        counts: Map.update(acc.counts, id, 1, &(&1 + 1)),
        reasons: Map.update(acc.reasons, id, reasons, &MapSet.union(&1, reasons)),
        scanned_s: acc.scanned_s + (get_in(row, ["opportunity_evidence", "fine_scanned_s"]) || 0),
        evaluations:
          acc.evaluations + (get_in(row, ["opportunity_evidence", "total_evaluation_count"]) || 0),
        sessions: retained
    }
  end
end
