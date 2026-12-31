defmodule OrbitalDynamics.ReplayWorkers do
  @moduledoc false
  import ExUnit.Assertions
  import ExUnit.Callbacks, only: [on_exit: 1]

  def identity(modules, apps) do
    extra = for app <- apps, module <- Application.spec(app, :modules), do: module

    beams =
      for m <- [__MODULE__ | modules ++ extra],
          do: {m, :crypto.hash(:sha256, File.read!(:code.which(m)))}

    native =
      for app <- apps,
          path <- Path.wildcard(Path.join(:code.priv_dir(app), "*.so")),
          do: {app, Path.basename(path), :crypto.hash(:sha256, File.read!(path))}

    {MissionReplay.Worker.identity(), digest({beams, native})}
  end

  defp digest(term), do: :crypto.hash(:sha256, :erlang.term_to_binary(term, [:deterministic]))

  def run(module, index, job, observer) do
    {us, result} = :timer.tc(module, :run, [job])

    if observer do
      send(observer, {:ready, self(), digest(result)})

      receive do
        :deliver -> :ok
      after
        15000 -> raise "delivery barrier expired"
      end
    end

    {index, digest(job), result, us, :erlang.memory(:total)}
  end

  defp assemble(inputs, replies) do
    sorted = Enum.sort_by(replies, &elem(&1, 0))
    expected = Enum.with_index(inputs, fn job, i -> {i, digest(job), job.name} end)
    actual = Enum.map(sorted, fn {i, key, result, _, _} -> {i, key, result.name} end)
    if expected != actual, do: raise(ArgumentError, "incomplete or mismatched replay")
    Enum.map(sorted, &elem(&1, 2))
  end

  # Each job and its result share a :name field used to check ordered assembly.
  # Hold the first completed job until the second has been delivered. Repeat
  # with placement reversed, then lose the second job before delivery.
  def check(module, [first_job, second_job | rest] = jobs, apps, extra \\ []) do
    unless Node.alive?() do
      {_, 0} = System.cmd("epmd", ["-daemon"])
      {:ok, _} = Node.start(:"replay_#{System.pid()}@127.0.0.1", :longnames)
      on_exit(fn -> Node.stop() end)
    end

    modules = [module | extra]
    build = identity(modules, apps)
    {peer, a} = peer(build, modules, apps)
    {_, b} = peer(build, modules, apps)
    assert node(a) != node(b)
    local = Enum.with_index(jobs, fn j, i -> run(module, i, j, nil) end)
    expected = assemble(jobs, local)

    submit = fn pid, i, input, barrier ->
      Task.Supervisor.async_nolink(pid, __MODULE__, :run, [module, i, input, barrier])
    end

    for bad <- [
          tl(local),
          local ++ [hd(local)],
          List.update_at(local, 0, &put_elem(&1, 1, "wrong"))
        ] do
      assert_raise ArgumentError, fn -> assemble(jobs, bad) end
    end

    for {first, next} <- [{a, b}, {b, a}] do
      earlier = submit.(first, 0, first_job, self())
      assert_receive {:ready, pid, hash}, 10000
      assert hash == digest(hd(expected))
      later = Task.await(submit.(next, 1, second_job, nil), 10000)
      send(pid, :deliver)

      results = [
        later,
        Task.await(earlier, 10000)
        | remaining(rest, first, next, submit)
      ]

      assert assemble(jobs, results) === expected

      IO.inspect({node(first), Enum.map(results, &{elem(&1, 3), elem(&1, 4)})},
        label: "worker us and VM bytes"
      )
    end

    lost = submit.(a, 1, second_job, self())
    assert_receive {:ready, _, hash}, 10000
    assert hash == digest(Enum.at(expected, 1))

    saved = [
      Task.await(submit.(b, 0, first_job, nil), 10000)
      | remaining(rest, b, b, submit)
    ]

    assert_raise ArgumentError, fn -> assemble(jobs, saved) end
    :ok = :peer.stop(peer)
    ref = lost.ref
    assert_receive {:DOWN, ^ref, :process, _, reason}, 10000
    assert reason in [:noconnection, :shutdown, :killed]
    refute_received {^ref, _}
    recovered = Task.await(submit.(b, 1, second_job, nil), 10000)
    assert assemble(jobs, [recovered | saved]) === expected
    assert_raise ArgumentError, fn -> assemble(jobs, [recovered, recovered | saved]) end

    IO.inspect(
      {Enum.map(local, &elem(&1, 3)), :erlang.memory(:total), :erlang.external_size(jobs),
       :erlang.external_size(expected)},
      label: "local us, VM, input and result bytes"
    )

    expected
  end

  defp remaining(rest, a, b, submit) do
    for {job, i} <- Enum.with_index(rest, 2) do
      pid = if rem(i, 2) == 0, do: a, else: b
      Task.await(submit.(pid, i, job, nil), 10000)
    end
  end

  defp peer(build, modules, apps) do
    {:ok, pid, target} =
      :peer.start(%{
        name: :peer.random_name(),
        host: ~c"127.0.0.1",
        longnames: true,
        connection: :standard_io,
        args: [~c"+S", ~c"2:2", ~c"-setcookie", Atom.to_charlist(Node.get_cookie())]
      })

    on_exit(fn -> if Process.alive?(pid), do: :peer.stop(pid) end)
    :ok = :erpc.call(target, :code, :add_paths, [:code.get_path()])
    {:ok, _} = :erpc.call(target, Application, :ensure_all_started, [:orbital_dynamics])
    ^build = :erpc.call(target, __MODULE__, :identity, [modules, apps])
    {pid, :erpc.call(target, MissionReplay.Worker, :start, [])}
  end
end
