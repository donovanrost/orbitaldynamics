defmodule Orbital.MissionAnalysis.SparseDiscovery do
  @moduledoc false
  alias Orbital.MissionAnalysis.{DiscoveryBatch, ReportData}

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
        nodes \\ [node()]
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

    work = fn {asset, candidates, shard} ->
      try do
        {sampler, lookup} = shard.()
        local = %{template | state_at: sampler, reference_screen: lookup}

        case analyze.(asset, candidates, local) do
          {:ok, rows, sessions} ->
            {:ok, asset.id, rows, DiscoveryBatch.pack_sessions(sessions, scene)}

          error ->
            error
        end
      rescue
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
        {:admit, selector, charge, limit, shard_limit} ->
          admitted_results(
            assets,
            nodes,
            workers,
            project,
            template,
            selector,
            charge,
            limit,
            shard_limit,
            batch_size,
            work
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
              |> Stream.map(&{asset, &1, shard})
            end)

          jobs
          |> Stream.zip(Stream.cycle(nodes))
          |> Stream.chunk_every(workers)
          |> Stream.flat_map(&dispatch(&1, workers, work))
      end

    initial = %{
      opportunities: [],
      sessions: %{},
      counts: %{},
      reasons: %{},
      evaluations: 0,
      scanned_s: 0.0
    }

    request_count = length(requests)

    Enum.reduce_while(results, {:ok, initial}, fn
      {:ok, {:ok, id, rows, sessions}}, {:ok, acc} ->
        rows = filter.(rows)

        case deliver(sink, id, rows, request_count - length(rows)) do
          :ok -> {:cont, {:ok, Enum.reduce(rows, acc, &collect(&1, &2, sessions, scene))}}
          {:error, why} -> {:halt, {:error, {:discovery_sink_failed, id, why}}}
        end

      {:ok, {:error, _} = error}, _ ->
        {:halt, error}

      {:ok, {:raised, error, stack}}, _ ->
        reraise error, stack

      {:exit, reason}, _ ->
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

        reasons =
          Map.new(excluded, fn {id, omitted} ->
            values = Map.get(acc.reasons, id, MapSet.new())

            values =
              if omitted > 0, do: MapSet.put(values, "no_conservative_opportunity"), else: values

            {id, Enum.sort(values)}
          end)

        {:ok, [], acc.sessions, acc.opportunities |> Enum.reverse() |> Enum.concat(),
         {summary, reasons}}

      error ->
        error
    end
  catch
    {:admission_failure, reason} -> {:error, reason}
  end

  # Give each spacecraft a provisional share of the remaining mission budget.
  # The usual shard performs admission and search in the same process. If its
  # share is too small, settle the whole window before spending unused shares.
  defp admitted_results(
         assets,
         nodes,
         workers,
         project,
         template,
         select,
         charge,
         limit,
         shard_limit,
         batch_size,
         work
       ) do
    assets
    |> Stream.zip(Stream.cycle(nodes))
    |> Stream.chunk_every(workers)
    |> Stream.transform(0, fn window, used ->
      share =
        case limit do
          {:per_spacecraft, allowance} -> allowance
          mission -> div(mission - used, length(window))
        end

      jobs =
        Enum.map(window, fn {asset, worker} -> {{asset, project.(asset, worker)}, worker} end)

      prepared =
        dispatch(jobs, workers, fn {asset, shard} ->
          {state_at, screen} = shard.()
          local = %{template | state_at: state_at, reference_screen: screen}
          batches = select.(asset, local) |> request_batches(asset, batch_size)
          costs = Enum.map(batches, &charge.(asset, &1, local))
          total = Enum.sum(costs)
          peak = Enum.max(costs)
          search = fn -> Enum.map(batches, &work.({asset, &1, fn -> {state_at, screen} end})) end

          result =
            if total <= share and peak <= shard_limit,
              do: {:done, search.()},
              else: {:pending, search}

          {asset.id, total, peak, result}
        end)
        |> Enum.map(&unwrap!/1)

      spent =
        Enum.reduce(prepared, used, fn {id, cost, peak, _}, acc ->
          if peak > shard_limit,
            do:
              raise(
                ArgumentError,
                "sparse discovery asset #{id} batch needs #{peak} grid samples; in-flight per-worker limit is #{shard_limit}"
              )

          if match?({:per_spacecraft, _}, limit) and cost > share,
            do:
              raise(
                ArgumentError,
                "sparse discovery asset #{id} needs #{cost} grid samples; spacecraft limit is #{share}"
              )

          if is_integer(limit) and acc + cost > limit,
            do:
              raise(
                ArgumentError,
                "sparse discovery needs at least #{acc + cost} grid samples through asset #{id}; mission limit is #{limit}"
              )

          acc + cost
        end)

      rows =
        Enum.zip(prepared, window)
        |> Enum.flat_map(fn
          {{_, _, _, {:done, rows}}, _} ->
            rows

          {{_, _, _, {:pending, search}}, {_, worker}} ->
            unwrap!({:ok, DiscoveryBatch.on_node(worker, search)})
        end)

      {Enum.map(rows, &{:ok, &1}), spent}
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

  defp unwrap!({:ok, {:raised, error, stack}}), do: reraise(error, stack)
  defp unwrap!({:ok, {:error, reason}}), do: throw({:admission_failure, reason})
  defp unwrap!({:exit, reason}), do: throw({:admission_failure, {:discovery_worker_exit, reason}})
  defp unwrap!({:ok, value}), do: value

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
  def request_batches(requests, _asset, nil), do: [requests]
  def request_batches([], _asset, _size), do: [[]]
  def request_batches(requests, asset, size), do: Enum.chunk_every(requests, size.(asset))

  defp deliver(:summary, _, _, _), do: :ok

  defp deliver(sink, id, rows, count) do
    case sink.(%{
           "asset_id" => id,
           "analyses" => ReportData.encode(rows),
           "indexed_exclusions" => count
         }) do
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
      if opportunities == [] do
        acc.sessions
      else
        session = DiscoveryBatch.restore_session(Map.fetch!(sessions, key), scene)
        Map.put(acc.sessions, key, session)
      end

    %{
      acc
      | opportunities:
          if(opportunities == [],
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
