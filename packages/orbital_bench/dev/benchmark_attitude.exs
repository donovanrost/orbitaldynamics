defmodule AttitudeMemory do
  def measure(pools, fun) do
    targets = Enum.uniq([node() | Enum.map(pools, &node/1)])
    pids = Enum.map(targets, &:erpc.call(&1, System, :pid, []))
    # Drop unreachable reference-counted results from previous batches outside the timer.
    for target <- targets do
      processes = :erpc.call(target, Process, :list, [])
      :ok = :erpc.call(target, Enum, :each, [processes, &:erlang.garbage_collect/1])
    end

    first = sample(pids)
    sampler = Task.async(fn -> collect(pids, first, 1) end)
    result = fun.()
    send(sampler.pid, :stop)
    {peaks, count} = Task.await(sampler)
    Map.merge(result, %{rss_bytes: peaks, samples: count})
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
    {out, 0} = System.cmd("ps", ["-o", "pid=,rss=", "-p", Enum.join(pids, ",")])

    sizes =
      for line <- String.split(out, "\n", trim: true), into: %{} do
        [pid, rss] = String.split(line)
        {pid, String.to_integer(rss) * 1024}
      end

    peaks =
      Map.new(Enum.with_index(pids), fn {pid, i} -> {"process_#{i}", Map.fetch!(sizes, pid)} end)

    Map.put(peaks, "aggregate", Enum.sum(Map.values(peaks)))
  end
end

alias Orbital.Bench.AttitudeBaseline
[mode, workload, file] = System.argv()

{kind, n} =
  Map.fetch!(
    %{"W1" => {:day, 1}, "W2" => {:day, 64}, "W3" => {:short, 1024}, "W4" => {:history, 8}},
    workload
  )

AttitudeBaseline.with_workers(String.to_existing_atom(mode), fn pools ->
  runs =
    for _ <- 1..4 do
      AttitudeMemory.measure(pools, fn -> AttitudeBaseline.run(pools, kind, n) end)
    end

  [_] = Enum.uniq_by(runs, fn r -> Enum.map(r.rows, & &1.digest) end)

  File.write!(
    file,
    :json.encode(%{
      build: AttitudeBaseline.identity(),
      workload: workload,
      mode: mode,
      runs: runs
    })
  )
end)
