defmodule Orbital.Resources.ShadowContinuityTest do
  use ExUnit.Case, async: false
  alias Orbital.Resources.{ShadowHistory, ShadowStudy}
  @moduletag :integration
  @moduletag timeout: 120_000
  @fixtures Path.expand("fixtures/shadow_observation", __DIR__)
  @root Path.expand("../../..", __DIR__)

  defp build(tmp) do
    example = Path.join(@root, "examples/shadow_continuity_consumer")
    File.cp_r!(Path.join(example, "src"), Path.join(tmp, "src"))

    for file <- ~w(histories.txt replay.bin),
        do: File.cp!(Path.join(@fixtures, file), Path.join(tmp, file))

    manifest = File.read!(Path.join(example, "Cargo.toml.in"))
    dep = "orbital_resources_shadow_observation"

    File.write!(
      Path.join(tmp, "Cargo.toml"),
      manifest <> ~s(#{dep} = { path = "#{@root}/crates/#{dep}" }\n)
    )

    target = Path.join(tmp, "build")

    {out, code} =
      System.cmd("cargo", ["build", "--release", "--offline", "--target-dir", target],
        cd: tmp,
        stderr_to_stdout: true
      )

    assert code == 0, out
    Path.join(target, "release/shadow_continuity_consumer")
  end

  defp worker do
    {:ok, peer, _} = :peer.start_link(%{connection: :standard_io, args: [~c"+S", ~c"2:2"]})
    :ok = :peer.call(peer, :code, :add_paths, [:code.get_path()])
    peer
  end

  @tag :tmp_dir
  test "worker retry restores the declared history while simulated restart keeps storage", %{
    tmp_dir: tmp
  } do
    exe = build(tmp)
    {rows, _} = ShadowStudy.load()
    indexed = Map.new(rows, &{&1["id"], &1})

    jobs =
      for line <- File.stream!(Path.join(@fixtures, "histories.txt")) do
        args = for field <- String.split(line), do: hd(String.split(field, "="))
        assert ShadowHistory.expected(args, indexed) == line
        assert System.cmd(exe, args) == {line, 0}
        {args, line}
      end

    a = worker()
    b = worker()

    try do
      refute :peer.call(a, :os, :getpid, []) == :peer.call(b, :os, :getpid, [])

      for {order, swap} <- [{Enum.with_index(jobs), 0}, {Enum.reverse(Enum.with_index(jobs)), 1}],
          {{args, line}, i} <- order do
        peer = if rem(i + swap, 2) == 0, do: a, else: b
        assert :peer.call(peer, System, :cmd, [exe, args]) == {line, 0}
      end

      {args, line} = Enum.find(jobs, fn {[id | _], _} -> id == "after" end)
      monitor = Process.monitor(a)
      assert :peer.call(a, ShadowHistory, :lose_result, [exe, args]) == :completed
      :peer.stop(a)
      assert_receive {:DOWN, ^monitor, :process, ^a, _}, 5000
      assert :peer.call(b, System, :cmd, [exe, args]) == {line, 0}
    after
      for peer <- [a, b], Process.alive?(peer), do: :peer.stop(peer)
    end
  end
end
