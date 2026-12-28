defmodule Orbital.Resources.ShadowHostTest do
  use ExUnit.Case, async: false
  alias Orbital.Resources.{ShadowFrame, ShadowStudy}
  @moduletag :integration
  @root Path.expand("../../../../..", __DIR__)
  @bin "orbital_resources_shadow_observation"
  @dir Path.expand("../../../tmp/shadow", __DIR__)

  defp start_host do
    target = Path.expand(System.get_env("CARGO_TARGET_DIR", "target"), @root)
    path = Path.join([target, "release", @bin])
    Port.open({:spawn_executable, path}, [:binary, :exit_status, {:packet, 4}])
  end

  defp exchange(port, frame) do
    true = Port.command(port, frame)

    receive do
      {^port, {:data, reply}} -> reply
      {^port, {:exit_status, status}} -> flunk("host exited with #{status}")
    after
      5000 -> flunk("host response timed out")
    end
  end

  defp fields(
         <<rank, mask::little-32, present, deadline::little-64, slot::binary-size(68),
           rest::binary>>
       ) do
    %{outcome: rank, reasons: mask, deadline: {present, deadline}, slot: slot, diagnostics: rest}
  end

  defp compare(port, c, check \\ fn _ -> :ok end) do
    frame = ShadowFrame.encode(c)
    reply = exchange(port, frame)

    try do
      expected = fields(ShadowFrame.expected(c))
      actual = fields(reply)

      for key <- [:outcome, :reasons, :deadline, :slot] do
        assert actual[key] == expected[key],
               "#{c["id"]} #{key} expected #{inspect(expected[key], limit: :infinity)} got #{inspect(actual[key], limit: :infinity)}"
      end

      assert byte_size(actual.diagnostics) == 336
      assert :binary.last(actual.diagnostics) == 2
      ground = ShadowStudy.ground(c)
      assert ground == c["ground"]
      assert actual.outcome <= ShadowStudy.rank(ground)
      check.(actual)
      {reply, actual.outcome == ShadowStudy.rank(ground)}
    rescue
      e ->
        evidence = %{
          row: c,
          frame: Base.encode16(frame),
          result: Base.encode16(reply),
          error: Exception.message(e)
        }

        File.write!(
          Path.join(@dir, "first-divergence.txt"),
          inspect(evidence, limit: :infinity, printable_limit: :infinity)
        )

        reraise e, __STACKTRACE__
    end
  end

  defp sequences(port, rows, sequences) do
    cases = Map.new(rows, &{&1["id"], &1})

    for {name, ids} <- sequences do
      Enum.reduce(ids, nil, fn id, prior ->
        c = Map.fetch!(cases, id)
        frame = ShadowFrame.encode(c)

        slot =
          <<1, :binary.at(frame, 15), :binary.at(frame, 19), binary_part(frame, 240, 65)::binary>>

        {reply, _} =
          compare(port, c, fn result ->
            if prior && name != "offline", do: assert(slot == prior)

            if result.outcome == 2 do
              <<binding::binary-size(59), generation::little-64, 0>> = slot
              assert result.slot == <<binding::binary, generation + 1::little-64, 1>>
            else
              assert result.slot == slot
            end
          end)

        fields(reply).slot
      end)
    end
  end

  test "the recorded stream is deterministic and bounded by independent ground evidence" do
    {output, status} =
      System.cmd("cargo", ~w(build --locked --offline --release -p) ++ [@bin],
        cd: @root,
        stderr_to_stdout: true
      )

    assert status == 0, output
    File.mkdir_p!(@dir)
    {rows, sequences} = ShadowStudy.load()
    port = start_host()
    replay = start_host()

    {results, agreements} =
      Enum.map_reduce(rows, 0, fn c, n ->
        {reply, same} = compare(port, c)
        compare(replay, c, fn actual -> assert actual == fields(reply) end)
        {{c["id"], reply}, n + if(same, do: 1, else: 0)}
      end)

    Port.close(replay)
    assert {length(results), agreements, length(results) - agreements} == {100, 66, 34}
    indexed = Map.new(results)

    pairs =
      for c <- rows, base = c["base"] do
        compare(port, c, fn actual -> assert actual.outcome <= fields(indexed[base]).outcome end)
      end

    assert length(pairs) == 39
    sequences(port, rows, sequences)
    File.write!(Path.join(@dir, "results.bin"), Enum.map(results, &elem(&1, 1)))
    if System.get_env("SHADOW_GROUND_TIMING") == "1", do: time(port, rows)
    Port.close(port)
  end

  defp ns(ticks), do: System.convert_time_unit(ticks, :native, :nanosecond)

  defp time(port, rows) do
    cases = rows |> Stream.cycle() |> Enum.take(1000)
    for c <- rows, do: compare(port, c)

    overhead =
      for _ <- 1..1000 do
        t = System.monotonic_time()
        System.monotonic_time() - t
      end

    IO.inspect(ns(Enum.at(Enum.sort(overhead), 499)), label: "timer median ns")

    for _ <- 1..5 do
      t = System.monotonic_time()

      samples =
        for c <- cases do
          start = System.monotonic_time()
          compare(port, c)
          System.monotonic_time() - start
        end

      dt = System.convert_time_unit(System.monotonic_time() - t, :native, :nanosecond)
      sorted = Enum.sort(samples)

      IO.inspect({1.0e12 / dt, ns(Enum.at(sorted, 499)), ns(List.last(sorted))},
        label: "comparisons/s, median and max ns"
      )

      assert dt <= 10_000_000_000
    end
  end
end
