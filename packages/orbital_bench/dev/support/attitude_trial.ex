defmodule Orbital.Bench.AttitudeTrial do
  @moduledoc false
  alias Orbital.Studies.Checkpoint.Implementation

  def rerun(report, indexes, pools, opts \\ []) do
    true = indexes != [] and Enum.all?(indexes, &(&1 in report.failed))
    source = %{id: report.id, build: report.build}

    run(pools, report.adapter, report.recipe, indexes, Keyword.put(opts, :expected, report.build))
    |> Map.put(:source, source)
  end

  def run([_ | _] = pools, adapter, recipe, indexes, opts \\ []) do
    true = indexes != [] and Enum.uniq(indexes) == indexes
    lanes = Keyword.get(opts, :lanes, div(8, length(pools)))
    chunk = Keyword.get(opts, :chunk, 1)
    true = is_integer(lanes) and lanes > 0 and is_integer(chunk) and chunk > 0
    true = Enum.uniq_by(pools, &node/1) == pools
    build = Keyword.get_lazy(opts, :expected, &adapter.identity/0)
    id = Base.encode16(:crypto.strong_rand_bytes(12))
    run = %{id: id, adapter: adapter, recipe: recipe, build: build, lanes: lanes, chunk: chunk}

    context =
      {adapter, recipe, id, stamp(build), Keyword.get(opts, :timeout, 120_000),
       Keyword.get(opts, :clock, &now/0)}

    start = now()

    case handshake(pools, adapter, build) do
      :ok ->
        rows =
          indexes
          |> order(Keyword.get(opts, :order, :ascending))
          |> Enum.chunk_every(chunk)
          |> Enum.with_index()
          |> Enum.group_by(fn {_, i} -> rem(i, length(pools) * lanes) end, &elem(&1, 0))
          |> Task.async_stream(
            fn {i, jobs} ->
              lane(Enum.at(pools, rem(i, length(pools))), jobs, context)
            end,
            max_concurrency: length(pools) * lanes,
            timeout: :infinity
          )
          |> Enum.flat_map(fn {:ok, rows} -> rows end)

        report(run, rows, start)

      {:error, mismatch} ->
        report(Map.put(run, :refusal, mismatch), failures(indexes, :incompatible_build), start)
    end
  end

  defp handshake(pools, adapter, build) do
    Enum.reduce_while(pools, :ok, fn pool, _ ->
      target = node(pool)

      try do
        actual = :erpc.call(target, adapter, :identity, [], 5000)

        case Implementation.difference(build, actual) do
          nil -> {:cont, :ok}
          diff -> {:halt, {:error, {target, diff}}}
        end
      catch
        _, reason -> {:halt, {:error, {target, reason}}}
      end
    end)
  end

  defp order(indexes, :ascending), do: Enum.sort(indexes)
  defp order(indexes, :descending), do: Enum.sort(indexes, :desc)
  defp order(indexes, {:shuffle, seed}), do: Enum.sort_by(indexes, &:erlang.phash2({seed, &1}))

  defp lane(pool, jobs, context) do
    {rows, _} =
      Enum.map_reduce(jobs, false, fn indexes, lost ->
        if lost do
          {failures(indexes, :not_dispatched), true}
        else
          result = dispatch(pool, indexes, context)
          {result, Enum.any?(result, &(&1.status == :worker_lost))}
        end
      end)

    List.flatten(rows)
  end

  defp dispatch(pool, indexes, {adapter, recipe, id, build, timeout, clock}) do
    ref = make_ref()
    job = {adapter, recipe, id, ref, indexes}
    start = now()
    task = Task.Supervisor.async_nolink(pool, __MODULE__, :execute, [self(), job])

    case collect(task, ref, {start + timeout * 1000, clock}, nil) do
      {received, replies, elapsed, duplicate} ->
        verify(replies, indexes, {id, ref, pool, build}, recipe, duplicate, %{
          worker: node(pool),
          received_us: received,
          latency_us: received - start,
          residual_us: received - start - elapsed,
          input_bytes: :erlang.external_size(job)
        })

      cause ->
        failures(indexes, cause)
    end
  catch
    :exit, _ -> failures(indexes, :worker_lost)
  end

  # A task sends the finite chunk before exiting. Its monitor seals the stream:
  # signals from this sender arrive in order, including a second, identical send.
  defp collect(%Task{ref: monitor, pid: pid} = task, ref, {limit, clock} = deadline, result) do
    receive do
      {^ref, ^pid, replies, elapsed} ->
        received = clock.()

        cond do
          received > limit ->
            discard(task, ref)
            :late

          result == nil ->
            collect(task, ref, deadline, {received, replies, elapsed, false})

          true ->
            collect(task, ref, deadline, put_elem(result, 3, true))
        end

      {^monitor, :sealed} ->
        collect(task, ref, deadline, result)

      {:DOWN, ^monitor, :process, ^pid, :normal} ->
        result || :missing

      {:DOWN, ^monitor, :process, ^pid, :noconnection} ->
        :worker_lost

      {:DOWN, ^monitor, :process, ^pid, _} ->
        :task_exit
    after
      max(0, div(limit - now() + 999, 1000)) ->
        discard(task, ref)
        :timeout
    end
  end

  # Even a successful shutdown reply cannot reverse a deadline. Drain payloads
  # already in the mailbox before this lane accepts another chunk.
  defp discard(task, ref) do
    Task.shutdown(task, :brutal_kill)
    drain(ref)
  end

  defp drain(ref) do
    receive do
      {^ref, _, _, _} -> drain(ref)
    after
      0 -> :ok
    end
  end

  def execute(owner, {adapter, recipe, id, ref, indexes}) do
    start = now()
    [pool | _] = Process.get(:"$ancestors")
    binding = {id, ref, pool, stamp(adapter.identity())}

    rows =
      for index <- indexes do
        {status, scientific, timings} = adapter.execute(recipe, index)

        {encode, {payload, digest}} =
          :timer.tc(fn ->
            payload = :erlang.term_to_iovec(scientific, [:deterministic])
            {payload, hash(payload)}
          end)

        %{
          index: index,
          status: status,
          binding: binding,
          input: stamp({recipe, index, status, digest}),
          payload: payload,
          digest: digest,
          timings_us: timings,
          encode_us: encode
        }
      end

    message = {ref, self(), rows, now() - start}
    adapter.deliver(owner, message)
    :sealed
  end

  defp verify(rows, indexes, binding, recipe, duplicate, meta) do
    if is_list(rows) and Enum.all?(rows, &valid_row?/1) do
      verify_rows(rows, indexes, binding, recipe, duplicate, meta)
    else
      failures(indexes, :integrity)
    end
  end

  defp valid_row?(%{
         index: _,
         status: _,
         binding: _,
         input: _,
         digest: _,
         timings_us: _,
         encode_us: _,
         payload: parts
       }),
       do: is_list(parts) and Enum.all?(parts, &is_binary/1)

  defp valid_row?(_), do: false

  defp verify_rows(rows, indexes, binding, recipe, duplicate, meta) do
    groups = Enum.group_by(rows, & &1.index)
    alien = Map.keys(groups) -- indexes != []

    for {index, i} <- Enum.with_index(indexes) do
      case Map.get(groups, index, []) do
        [] ->
          %{index: index, status: if(alien, do: :alien, else: :missing)}

        [row | extra] ->
          {verify, digest} = :timer.tc(fn -> hash(row.payload) end)

          status =
            cond do
              alien -> :alien
              duplicate or extra != [] -> :duplicate
              row.binding != binding -> :incompatible_build
              row.input != stamp({recipe, index, row.status, row.digest}) -> :incompatible_input
              row.digest != digest -> :integrity
              row.status not in [:ok, :scenario_error] -> :alien
              true -> row.status
            end

          Map.merge(meta, %{
            index: index,
            status: status,
            digest: Base.encode16(digest, case: :lower),
            timings_us: row.timings_us,
            encode_us: row.encode_us,
            verify_us: verify,
            result_bytes: IO.iodata_length(row.payload),
            input_bytes: if(i == 0, do: meta.input_bytes, else: 0),
            residual_us: if(i == 0, do: meta.residual_us, else: 0)
          })
      end
    end
  end

  defp report(run, rows, start) do
    ordered = Enum.sort_by(rows, & &1.index)
    failures = Enum.reject(ordered, &(&1.status in [:ok, :scenario_error]))
    latencies = Enum.sort(for %{latency_us: t} <- ordered, do: t)
    last = Enum.max(for(%{received_us: t} <- ordered, do: t), fn -> start end)

    report =
      Map.merge(run, %{
        status: if(failures == [], do: :complete, else: :incomplete),
        rows: ordered,
        failed: Enum.map(failures, & &1.index),
        causes: Enum.group_by(failures, & &1.status, & &1.index),
        p99_us: percentile(latencies, 0.99),
        p50_us: percentile(latencies, 0.5)
      })

    stop = now()
    wall = max(1, stop - start)

    Map.merge(report, %{
      wall_us: wall,
      aggregation_us: stop - last,
      per_second: (length(rows) - length(failures)) * 1.0e6 / wall
    })
  end

  defp percentile([], _), do: nil
  defp percentile(sorted, q), do: Enum.at(sorted, ceil(length(sorted) * q) - 1)
  defp failures(indexes, cause), do: Enum.map(indexes, &%{index: &1, status: cause})
  defp stamp(term), do: :crypto.hash(:sha256, :erlang.term_to_binary(term, [:deterministic]))

  defp hash(parts),
    do:
      Enum.reduce(parts, :crypto.hash_init(:sha256), &:crypto.hash_update(&2, &1))
      |> :crypto.hash_final()

  defp now, do: System.monotonic_time(:microsecond)
end
