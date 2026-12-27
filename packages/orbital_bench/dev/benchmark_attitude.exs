defmodule AttitudeMemory do
  def measure(pools, fun) do
    targets = Enum.uniq([node() | Enum.map(pools, &node/1)])
    pids = Enum.map(targets, &:erpc.call(&1, System, :pid, []))
    # Drop unreachable reference-counted results from previous batches outside the timer.
    for target <- targets do
      processes = :erpc.call(target, Process, :list, [])
      :ok = :erpc.call(target, Enum, :each, [processes, &:erlang.garbage_collect/1])
    end

    before = traffic(targets)
    first = sample(pids)
    sampler = Task.async(fn -> collect(pids, first, 1) end)
    result = fun.()
    send(sampler.pid, :stop)
    {peaks, count} = Task.await(sampler)

    traffic =
      Map.new(traffic(targets), fn {target, n} -> {target, n - Map.fetch!(before, target)} end)

    workers =
      for {target, i} <- Enum.with_index(targets), into: %{} do
        rows = Enum.filter(result.rows, &(&1.worker == target))
        max_bytes = Enum.max(Enum.map(rows, & &1.result_bytes), fn -> 0 end)
        cap = if rows == [], do: 0, else: result.lanes * result.chunk

        {target,
         %{
           rss_bytes: peaks["process_#{i}"],
           scenarios: length(rows),
           kernel_us: Enum.sum_by(rows, & &1.timings_us.kernel),
           schedulers: :erpc.call(target, :erlang, :system_info, [:schedulers_online]),
           dirty_cpu: :erpc.call(target, :erlang, :system_info, [:dirty_cpu_schedulers_online]),
           max_in_flight: cap,
           max_payload_bytes: cap * max_bytes
         }}
      end

    Map.merge(result, %{rss_bytes: peaks, samples: count, workers: workers, wire_bytes: traffic})
  end

  defp traffic(targets) do
    for {target, port} <- :erlang.system_info(:dist_ctrl), target in targets, into: %{} do
      {:ok, stats} = :inet.getstat(port, [:send_oct, :recv_oct])
      {target, stats[:send_oct] + stats[:recv_oct]}
    end
  end

  defp collect(pids, peaks, n) do
    receive do
      :stop -> {peaks, n}
    after
      20 ->
        next = Map.merge(peaks, sample(pids), fn _, a, b -> max(a, b) end)
        collect(pids, next, n + 1)
    end
  end

  defp sample(pids) do
    sizes =
      case :os.type() do
        {:unix, :linux} ->
          Map.new(pids, fn pid ->
            [_, rss] = Regex.run(~r/^VmRSS:\s+(\d+) kB/m, File.read!("/proc/#{pid}/status"))
            {pid, String.to_integer(rss) * 1024}
          end)

        _ ->
          ps(pids)
      end

    peaks =
      Map.new(Enum.with_index(pids), fn {pid, i} -> {"process_#{i}", Map.fetch!(sizes, pid)} end)

    Map.put(peaks, "aggregate", Enum.sum(Map.values(peaks)))
  end

  defp ps(pids) do
    {out, 0} = System.cmd("ps", ["-o", "pid=,rss=", "-p", Enum.join(pids, ",")])

    for line <- String.split(out, "\n", trim: true), into: %{} do
      [pid, rss] = String.split(line)
      {pid, String.to_integer(rss) * 1024}
    end
  end
end

alias Orbital.Bench.AttitudeBaseline
[mode, workload, file] = System.argv()

{kind, n} =
  Map.fetch!(
    %{"W1" => {:day, 1}, "W2" => {:day, 64}, "W3" => {:short, 1024}, "W4" => {:history, 8}},
    workload
  )

mode_arg =
  case mode do
    "bridge" ->
      System.fetch_env!("ATTITUDE_WORKERS") |> String.split(",") |> Enum.map(&String.to_atom/1)

    "peers" ->
      :peers

    "local" ->
      :local
  end

chunk = String.to_integer(System.get_env("ATTITUDE_CHUNK", "1"))

AttitudeBaseline.with_workers(mode_arg, fn pools ->
  runs =
    for _ <- 1..4 do
      AttitudeMemory.measure(pools, fn -> AttitudeBaseline.run(pools, kind, n, chunk: chunk) end)
    end

  for run <- runs do
    :complete = run.status
    true = Enum.map(run.rows, & &1.index) == Enum.to_list(0..(n - 1))

    for pool <- pools do
      worker = run.workers[node(pool)]
      true = worker.kernel_us > 0 and worker.scenarios > 0 and worker.dirty_cpu >= run.lanes
    end
  end

  [_] = Enum.uniq_by(runs, fn r -> Enum.map(r.rows, & &1.digest) end)

  File.write!(
    file,
    :json.encode(%{
      build: AttitudeBaseline.identity(),
      workload: workload,
      mode: mode,
      runs: Enum.map(runs, &Map.drop(&1, [:recipe, :adapter, :build]))
    })
  )
end)
