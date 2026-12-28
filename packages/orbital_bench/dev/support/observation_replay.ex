defmodule Orbital.Bench.ObservationReplay do
  @moduledoc false
  alias Orbital.Bench.AttitudeTrial
  @root Path.expand("../../../..", __DIR__)
  @fixtures Path.expand("../../native/observation/fixtures", __DIR__)
  @bin "orbital_bench_observation"
  @cases ~w(nominal nominal exact lapse expired before overflow stale fix rate)

  def cases, do: @cases
  def fixture(name), do: Path.join(@fixtures, name <> ".bin")
  def read(name), do: File.read!(fixture(name))

  def build! do
    {_, 0} = System.cmd("cargo", ~w(build --release --locked --offline -p) ++ [@bin], cd: @root)
    :ok
  end

  defp binary do
    target = Path.expand(System.get_env("CARGO_TARGET_DIR", "target"), @root)
    Path.join([target, "release", @bin])
  end

  def identity do
    %{
      "binary" => hash(File.read!(binary())),
      "input" => hash(read("input")),
      "adapter" => Base.encode16(__MODULE__.module_info(:md5)),
      "trial" => Base.encode16(AttitudeTrial.module_info(:md5))
    }
  end

  defp hash(bytes), do: Base.encode16(:crypto.hash(:sha256, bytes), case: :lower)
  def digest(output), do: hash(:erlang.term_to_binary(output, [:deterministic]))

  def record!(dir) do
    recorder = Path.join(Path.dirname(binary()), "observation_record")
    {_, 0} = System.cmd(recorder, [dir])
    {_, 0} = System.cmd(recorder, ["nadir", dir])
    {_, 0} = System.cmd(recorder, ["matched", dir])
    {_, 0} = System.cmd(recorder, ["verified", dir])
    {_, 0} = System.cmd(recorder, ["crosscheck", dir])
  end

  def standalone(name), do: standalone(name, fixture("input"))

  def standalone(name, path) do
    {bytes, 0} = System.cmd(binary(), [name, path])
    bytes
  end

  def deliver(owner, message), do: send(owner, message)

  defp open do
    port =
      Port.open({:spawn_executable, binary()}, [
        :binary,
        :exit_status,
        {:args, ["--port"]},
        {:packet, 4}
      ])

    <<>> = exchange(port, <<>>)
    port
  end

  defp exchange(port, packet) do
    true = Port.command(port, packet)

    receive do
      {^port, {:data, bytes}} -> bytes
      {^port, {:exit_status, status}} -> raise "replay exited with #{status}"
    after
      5000 -> raise "replay timeout"
    end
  end

  def execute({:recorded, selector, input, expected}, _index) do
    {:ok, ^expected, _} = result = execute({{selector}, input}, 0)
    result
  end

  def execute({selectors, input}, index) do
    request = [elem(selectors, index), 0, input]
    {startup, port} = :timer.tc(&open/0)

    try do
      {time, bytes} = :timer.tc(fn -> exchange(port, request) end)
      {:ok, bytes, %{startup: startup, exchange: time}}
    after
      Port.close(port)
    end
  end

  def run(pools, selectors, opts) do
    recipe = {List.to_tuple(selectors), read("input")}
    AttitudeTrial.run(pools, __MODULE__, recipe, Enum.to_list(0..(length(selectors) - 1)), opts)
  end

  def recorded(pools, input, expected, opts) do
    {selector, opts} = Keyword.pop(opts, :selector, "nominal")

    AttitudeTrial.run(
      pools,
      __MODULE__,
      {:recorded, selector, input, expected},
      [0, 1, 2, 3],
      opts
    )
  end

  def rss(pid) do
    {s, 0} = System.cmd("ps", ["-o", "rss=", "-p", to_string(pid)])
    String.to_integer(String.trim(s))
  end

  def steady(n) do
    request = ["nominal", 0, read("input")]
    port = open()

    try do
      expected = exchange(port, request)

      {time, :ok} =
        :timer.tc(fn ->
          Enum.each(1..n, fn _ -> ^expected = exchange(port, request) end)
        end)

      {:os_pid, child} = Port.info(port, :os_pid)

      %{
        node: node(),
        per_second: n * 1.0e6 / time,
        child_kib: rss(child),
        beam_kib: rss(System.pid()),
        digest: digest(expected)
      }
    after
      Port.close(port)
    end
  end
end
