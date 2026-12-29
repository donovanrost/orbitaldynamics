defmodule MissionReplayTest do
  use ExUnit.Case, async: false

  test "public ground APIs reproduce downstream decisions and scientific quantities" do
    assert length(MissionReplay.expected()) == 5

    [{_, base} | _] = inputs = MissionReplay.inputs()
    deadline = {"deadline", %{base | settle_s: 20000.0}}

    Enum.zip_with(
      inputs ++ [deadline],
      MissionReplay.expected() ++ [MissionReplay.deadlines()],
      fn job, [header | lines] ->
        result = MissionReplay.run(job)
        assert result === MissionReplay.run(job)
        assert header == "#{result.name} #{result.winner}"

        assert length(result.summary) == 3 and length(lines) == 3

        for {row, line} <- Enum.zip(result.summary, lines) do
          expected = String.split(line)
          assert length(row) == length(expected)

          for {actual, want} <- Enum.zip(row, expected) do
            if is_number(actual) do
              {value, ""} = Float.parse(want)
              assert_in_delta actual, value, 1.0e-8 + 1.0e-12 * abs(value)
            else
              assert actual == want
            end
          end
        end
      end
    )
  end

  test "a long collection and a clipped horizon exclude only the affected slots" do
    [{_, base} | _] = MissionReplay.inputs()

    result =
      MissionReplay.run({"policy", %{base | dwell_s: {700.0, 8.0, 6.0}, horizon_s: 15000.0}})

    assert result.winner == "east-2"
    assert hd(result.summary) == ~w(east-1 refused collection window)
    assert List.last(result.summary) == ~w(east-3 refused downlink no_contact)
  end

  alias MissionReplay.Worker
  @tag :integration
  test "supervised cases preserve all artifacts under reordered publication and explicit retry" do
    unless Node.alive?() do
      {_, 0} = System.cmd("epmd", ["-daemon"])
      {:ok, _} = Node.start(:"mission_#{System.pid()}@127.0.0.1", :longnames)
      on_exit(fn -> Node.stop() end)
    end

    {preparation, inputs} = :timer.tc(&MissionReplay.inputs/0)
    jobs = Enum.with_index(inputs)
    build = Worker.identity()
    {a, one} = peer(build)
    {_, two} = peer(build)
    assert node(one) != node(two)
    {local_us, local} = :timer.tc(fn -> Enum.map(inputs, &MissionReplay.run/1) end)

    {distributed_us, results} =
      :timer.tc(fn ->
        jobs
        |> Enum.chunk_every(2)
        |> Enum.flat_map(fn batch ->
          batch
          |> Enum.zip([one, two])
          |> Enum.map(fn {{input, i}, pid} -> submit(pid, i, input, nil) end)
          |> Task.await_many(20_000)
        end)
      end)

    assert ordered(results, inputs) === local
    # Change placement. Hold one completed job until its successor has published.
    [{first, 0}, {second, 1} | rest] = jobs
    pending = submit(two, 0, first, self())
    assert_receive {:ready, 0, pid}, 10_000
    later = Task.await(submit(one, 1, second, nil), 10_000)
    send(pid, :publish)
    earlier = Task.await(pending, 10_000)

    others =
      for {job, i} <- rest,
          do: Task.await(submit(if(rem(i, 2) == 0, do: two, else: one), i, job, nil), 10_000)

    assert ordered([later, earlier | others], inputs) === local
    memory = for sup <- [one, two], do: :erpc.call(node(sup), :erlang, :memory, [:total])
    {encode, bytes} = :timer.tc(fn -> :erlang.term_to_binary(results) end)
    {decode, ^results} = :timer.tc(fn -> :erlang.binary_to_term(bytes) end)

    IO.inspect(
      %{
        prepare_us: preparation,
        local_us: local_us,
        distributed_us: distributed_us,
        encode_us: encode,
        decode_us: decode,
        input_bytes: :erlang.external_size(inputs),
        result_bytes: byte_size(bytes),
        worker_vm_bytes: memory,
        caller_bytes: Process.info(self(), :memory)
      },
      label: "five cases"
    )

    lost = submit(one, 0, first, self())
    assert_receive {:ready, 0, _}, 10_000
    :ok = :peer.stop(a)
    ref = lost.ref
    assert_receive {:DOWN, ^ref, :process, _, reason}, 10_000
    assert reason in [:noconnection, :shutdown, :killed]
    refute_received {^ref, _}
    retried = Task.await(submit(two, 0, first, nil), 10_000)
    assert ordered([retried | tl(results)], inputs) === local
  end

  defp ordered(results, inputs) do
    sorted = Enum.sort_by(results, &elem(&1, 0))

    assert Enum.map(sorted, fn {i, r} -> {i, r.name} end) ==
             Enum.with_index(inputs, fn {name, _}, i -> {i, name} end)

    Enum.map(sorted, &elem(&1, 1))
  end

  defp submit(pid, i, input, barrier),
    do: Task.Supervisor.async_nolink(pid, Worker, :run, [i, input, barrier])

  defp peer(build) do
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
    ^build = :erpc.call(target, Worker, :identity, [])
    {pid, :erpc.call(target, Worker, :start, [])}
  end
end
