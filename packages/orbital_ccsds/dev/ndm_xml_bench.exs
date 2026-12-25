# From this package, prepare once, then run each stage in a fresh VM.
# ERL_FLAGS='+S 2:2' mix run dev/ndm_xml_bench.exs oem 100000 prepare /tmp
# ERL_FLAGS='+S 2:2' /usr/bin/time -l mix run dev/ndm_xml_bench.exs oem 100000 decode /tmp
# OEM: tokenize, decode, encode, kvn-decode, kvn-encode. OMM: tokenize, decode.
# OMM and CDM: paired, collection, standalone (retained XML iodata).
# Prefix a stage with heap- for a separate GC-traced run. idle measures VM overhead.
defmodule NdmXmlBench do
  alias Orbital.Ccsds.{Oem, Omm}

  def fixture("oem", n) do
    {:ok, m} = Oem.decode(File.read!("test/fixtures/g11.kvn"))
    [seg | _] = m.segments

    rows =
      for i <- 0..(n - 1) do
        epoch = NaiveDateTime.add(~N[2019-12-18 12:00:00.331], i) |> NaiveDateTime.to_iso8601()
        put_elem(Enum.at(seg.states, rem(i, seg.states.count)), 0, epoch)
      end

    meta =
      Map.put(seg.metadata, "STOP_TIME", max(seg.metadata["STOP_TIME"], elem(List.last(rows), 0)))

    %{m | segments: [Oem.Segment.new!(meta, rows, seg.covariances, seg.comments)]}
  end

  def xml("omm", n) do
    {:ok, m} = Omm.decode(File.read!("test/fixtures/g07.kvn"))
    {:ok, x} = Orbital.Ccsds.encode_ndm(%Orbital.Ccsds.Ndm{messages: List.duplicate(m, n)})
    x
  end

  def xml(type, n) do
    {:ok, x} = Oem.encode(fixture(type, n), format: :xml)
    x
  end

  def run([type, num, stage, dir]) do
    n = String.to_integer(num)
    path = Path.join(dir, type <> num)

    case stage do
      "prepare" ->
        File.write!(path <> ".xml", xml(type, n))

        if type == "oem" do
          {:ok, kvn} = Oem.encode(fixture(type, n))
          File.write!(path <> ".kvn", kvn)
        end

      "paired" ->
        stages = for name <- ["collection", "standalone"], do: {name, stage(name, type, n, path)}
        for {_, f} <- stages, do: sample(f, n)

        pairs =
          for i <- 1..8 do
            order = if rem(i, 2) == 1, do: stages, else: Enum.reverse(stages)
            Map.new(order, fn {name, f} -> {name, sample(f, n)} end)
          end

        IO.inspect({type, n, :us_per_record, pairs}, width: 180)

      "idle" ->
        :ok

      "heap-" <> name ->
        f = stage(name, type, n, path)

        pid =
          spawn_link(fn ->
            receive do
              :go -> {:ok, _} = f.()
            end
          end)

        :erlang.trace(pid, true, [:procs, :garbage_collection])
        send(pid, :go)
        IO.inspect({type, n, name, :heap_bytes, peak(pid, 0)})

      name ->
        f = stage(name, type, n, path)
        :erlang.garbage_collect()
        sample(f, n)
        times = Enum.map(1..5, fn _ -> sample(f, n) end)

        IO.inspect({type, n, name, :us_per_record, Enum.at(Enum.sort(times), 2), times},
          width: 200
        )
    end
  end

  defp stage(name, type, n, _) when name in ["collection", "standalone"] do
    {:ok, m} =
      case type do
        "omm" ->
          Omm.decode(File.read!("test/fixtures/g07.kvn"))

        "cdm" ->
          Code.require_file("cdm_examples.exs", __DIR__)
          Orbital.Ccsds.Cdm.decode(apply(CdmExamples, :repaired, ["b1c2-2.kvn"]))
      end

    doc = %Orbital.Ccsds.Ndm{messages: List.duplicate(m, n)}

    case name do
      "collection" ->
        fn -> Orbital.Ccsds.encode_ndm_to_iodata(doc) end

      "standalone" ->
        fn ->
          items =
            Enum.map(doc.messages, fn msg ->
              {:ok, data} = msg.__struct__.encode_to_iodata(msg, format: :xml)
              data
            end)

          {:ok, items}
        end
    end
  end

  defp stage(name, "oem", n, _) when name in ["encode", "kvn-encode"] do
    m = fixture("oem", n)
    format = if name == "encode", do: :xml, else: :kvn
    fn -> Oem.encode(m, format: format) end
  end

  defp stage(name, type, _, path) do
    x = File.read!(path <> if(name == "kvn-decode", do: ".kvn", else: ".xml"))
    IO.inspect(byte_size(x), label: "bytes")

    case name do
      "tokenize" ->
        fn -> {:ok, Orbital.Ccsds.Syntax.Xml.reduce(x, nil, fn _, _, _ -> nil end)} end

      "decode" when type == "omm" ->
        fn -> Orbital.Ccsds.decode_ndm(x) end

      stage when stage in ["decode", "kvn-decode"] ->
        fn -> Oem.decode(x) end
    end
  end

  defp sample(f, n) do
    parent = self()

    pid =
      spawn_link(fn ->
        {us, {:ok, _}} = :timer.tc(f)
        send(parent, {self(), us / n})
      end)

    receive do
      {^pid, t} -> t
    end
  end

  defp peak(pid, max_bytes) do
    receive do
      {:trace, ^pid, :exit, :normal} ->
        max_bytes

      {:trace, ^pid, _, data} when is_list(data) ->
        bytes =
          (data[:heap_block_size] + data[:old_heap_block_size]) * :erlang.system_info(:wordsize)

        peak(pid, max(max_bytes, bytes))
    end
  end
end

NdmXmlBench.run(System.argv())
