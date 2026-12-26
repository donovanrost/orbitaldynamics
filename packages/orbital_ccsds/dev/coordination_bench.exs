# Run one stage per VM. See test/fixtures/coordination/README.md.
Code.require_file("cdm_examples.exs", __DIR__)

defmodule CoordinationBench do
  alias Orbital.Ccsds.Cdm
  alias Orbital.Ccsds.Cdm.Coordination

  defp fixture("p11-2.kvn"), do: CdmExamples.repaired("p11-2.kvn")
  defp fixture(name), do: File.read!("test/fixtures/coordination/" <> name)

  def run(["single"]) do
    for {name, decode} <- [
          {"p11-2.kvn", &Cdm.decode/1},
          {"derived.kvn", &Coordination.decode(&1, format: :kvn)},
          {"example.xml", &Coordination.decode(&1, format: :xml)}
        ] do
      bytes = fixture(name)
      {:ok, _} = decode.(bytes)

      {us, _} =
        :timer.tc(fn ->
          for _ <- 1..3000, reduce: nil do
            _ -> {:ok, _} = decode.(bytes)
          end
        end)

      IO.inspect({name, byte_size(bytes), us / 3000})
    end
  end

  def run([format, stage, count, dir]) do
    path = Path.join(dir, "coordination-#{count}.#{format}")
    n = String.to_integer(count)

    if stage == "prepare" do
      {header, row} =
        case format do
          "json" ->
            {"",
             fixture("fixed.json")
             |> JSON.decode!()
             |> Map.fetch!("tracssCdms")
             |> hd()
             |> JSON.encode!()}

          "csv" ->
            [header, row] = String.split(fixture("derived.csv"), "\n", parts: 2)
            {header <> "\n", String.trim_trailing(row)}
        end

      File.open!(path, [:write, :raw, :binary, :delayed_write], fn file ->
        :ok = :file.write(file, header)

        Enum.each(1..n, fn i ->
          record =
            row
            |> String.replace("43013", Integer.to_string(100_000 + i))
            |> String.replace("2844.283804", "2844." <> Integer.to_string(100_000 + i))

          :ok = :file.write(file, [record, "\n"])
        end)
      end)
    else
      opts = [format: if(format == "json", do: :json, else: :csv)]
      chunks = File.stream!(path, 65536)
      count = fn {:ok, _}, n -> n + 1 end
      Coordination.stream(chunks, opts) |> Enum.take(1000)
      :erlang.garbage_collect()
      {rss, 0} = System.cmd("ps", ["-o", "rss=", "-p", System.pid()])
      IO.inspect({:warm_rss_bytes, String.to_integer(String.trim(rss)) * 1024})
      idle = :erlang.memory(:total)
      monitor = spawn_link(fn -> sample(idle) end)

      {acc, fun} =
        case stage do
          "count" -> {0, count}
          "collect" -> {[], fn {:ok, m}, ms -> [m | ms] end}
        end

      {us, {:ok, result}} = :timer.tc(fn -> Coordination.reduce(chunks, acc, fun, opts) end)
      send(monitor, {:stop, self()})

      peak =
        receive do
          {:peak, x} -> x
        end

      ^n = if is_integer(result), do: result, else: length(result)
      size = File.stat!(path).size

      IO.inspect(
        {format, stage, n,
         %{
           bytes_per_msg: size / n,
           us_per_msg: us / n,
           msg_s: n * 1.0e6 / us,
           mb_s: size / us,
           idle: idle,
           peak: peak
         }}
      )
    end
  end

  defp sample(peak) do
    receive do
      {:stop, pid} -> send(pid, {:peak, max(peak, :erlang.memory(:total))})
    after
      25 -> sample(max(peak, :erlang.memory(:total)))
    end
  end
end

CoordinationBench.run(System.argv())
