defmodule CcsdsBench do
  alias Orbital.Ccsds.{Covariance, Epoch, Header, Oem}
  alias Orbital.Evidence.TrajectoryComparison
  @origin "2000-01-01T12:00:00"
  def run do
    for n <- [10_000, 100_000], extra <- [false, true] do
      samples =
        for i <- 0..(n - 1) do
          epoch =
            Epoch.format(Orbital.Foundation.Epoch.new!(i, :utc), 0) |> String.trim_trailing("Z")

          ns = [7000.0, 0.0, 0.0, 0.0, 7.5, 0.0] ++ if(extra, do: [-0.008, 0.0, 0.0], else: [])
          List.to_tuple([epoch | ns])
        end

      meta = %{
        "OBJECT_NAME" => "TEST",
        "OBJECT_ID" => "1998-067A",
        "CENTER_NAME" => "EARTH",
        "REF_FRAME" => "EME2000",
        "TIME_SYSTEM" => "UTC",
        "START_TIME" => @origin,
        "STOP_TIME" => elem(List.last(samples), 0)
      }

      cov =
        if extra,
          do: [%Covariance{epoch: @origin, values: List.duplicate(0.0, 21) |> List.to_tuple()}],
          else: []

      msg = %Oem{
        header: %Header{
          version: "2.0",
          creation_date: "2001-01-01T00:00:00Z",
          originator: "BENCH"
        },
        segments: [Oem.Segment.new!(meta, samples, cov)]
      }

      for format <- [:kvn, :xml] do
        {:ok, bytes} = Oem.encode(msg, format: format)
        {:ok, decoded} = Oem.decode(bytes)
        tag = "#{format} rows=#{n} extra=#{extra}"
        measure(tag <> " decode", n, fn -> Oem.decode(bytes) end)
        measure(tag <> " encode", n, fn -> Oem.encode(msg, format: format) end)

        payload =
          Enum.sum_by(Tuple.to_list(hd(decoded.segments).states.batches), fn batch ->
            byte_size(batch.tags) + byte_size(batch.offsets) + byte_size(batch.data) +
              byte_size(batch.presence) + byte_size(batch.times)
          end)

        IO.puts("#{tag} packed_state_bytes/row=#{payload / n}")

        if !extra and format == :kvn do
          measure("planning import", n, fn ->
            Orbital.OrbitData.import_ccsds_oem(bytes, sample_index: 0)
          end)

          measure("epoch conversion", n, fn ->
            for row <- samples, do: Epoch.to_epoch(elem(row, 0), "UTC")
          end)

          measure("comparison rows", n, fn ->
            TrajectoryComparison.Oem.series(hd(decoded.segments), @origin)
          end)

          for copy <- [false, true] do
            measure("retain epoch copy=#{copy}", n, fn ->
              for [date | _] <-
                    Enum.map(:binary.split(bytes, "\n", [:global]), &:binary.split(&1, " ")),
                  byte_size(date) == 19 do
                if copy, do: :binary.copy(date), else: date
              end
            end)
          end
        end
      end
    end

    root = Path.expand("../../orbital_ccsds/test/fixtures/g10.xml", __DIR__)
    {:ok, omm} = Orbital.Ccsds.Omm.decode(File.read!(root))

    {:ok, collection} =
      Orbital.Ccsds.encode_ndm(%Orbital.Ccsds.Ndm{messages: List.duplicate(omm, 1000)})

    measure("collection", 1000, fn -> Orbital.Ccsds.decode_ndm(collection) end)
  end

  defp measure(label, n, fun) do
    times =
      for _ <- 1..3 do
        :erlang.garbage_collect()
        {us, result} = :timer.tc(fun)
        if match?({:error, _}, result), do: raise(inspect(result))
        us
      end

    IO.puts("#{label} median_us/row=#{Enum.at(Enum.sort(times), 1) / n}")
  end
end

defmodule TdmBench do
  alias Orbital.Ccsds.{Epoch, Header, Tdm}
  alias Orbital.Foundation.Epoch, as: FoundationEpoch

  @channels {{"RECEIVE_FREQ_1", 8.4e9}, {"TRANSMIT_FREQ_2", 7.2e9},
             {"TRANSMIT_FREQ_RATE_2", 1.25}, {"RANGE", 2500.0}, {"ANGLE_1", 172.0},
             {"ANGLE_2", 14.0}, {"TRANSMIT_PHASE_CT_2", "21525520150.052719"},
             {"DOPPLER_COUNT", 123_456_789}}
  def run(n, format, mix) do
    channels = if mix == "single", do: {elem(@channels, 0)}, else: @channels

    observations =
      for i <- 0..(n - 1) do
        {key, value} = elem(channels, rem(i, tuple_size(channels)))
        epoch = Epoch.format(FoundationEpoch.new!(div(i, tuple_size(channels)), :utc), 3)
        {key, epoch, value}
      end

    meta = %{
      "TIME_SYSTEM" => "UTC",
      "PARTICIPANT_1" => "STATION",
      "PARTICIPANT_2" => "SATELLITE",
      "MODE" => "SEQUENTIAL",
      "PATH" => "1,2,1"
    }

    msg = %Tdm{
      header: %Header{version: "2.0", creation_date: "2000-01-01T12:00:00Z", originator: "BENCH"},
      segments: [%Tdm.Segment{metadata: meta, observations: observations}]
    }

    wire = if format == :indented, do: :xml, else: format
    {enc, {:ok, bytes}} = :timer.tc(fn -> Tdm.encode(msg, format: wire) end)
    bytes = if format == :indented, do: indent(bytes, 0, <<>>), else: bytes
    if path = System.get_env("TDM_BENCH_OUTPUT"), do: File.write!(path, bytes)
    :erlang.garbage_collect()
    {dec, {:ok, decoded}} = :timer.tc(fn -> Tdm.decode(bytes) end)

    IO.inspect(%{
      format: format,
      observations: n,
      mix: mix,
      encode_us_per_obs: enc / n,
      decode_us_per_obs: dec / n,
      decoded_flat_bytes_per_obs:
        :erts_debug.flat_size(decoded) * :erlang.system_info(:wordsize) / n
    })

    if n == 100_000 and format == :kvn and mix == "mixed" do
      measure_layout("text triples", observations, n)

      {us, compact} =
        :timer.tc(fn ->
          for {k, t, v} <- observations do
            {:ok, parts} = Epoch.parts(t, "UTC")
            {k, parts, v}
          end
        end)

      measure_layout("parsed epoch triples", compact, n)

      {group_us, columns} =
        :timer.tc(fn ->
          {Enum.group_by(observations, &elem(&1, 0), fn {_, t, v} -> {t, v} end),
           Enum.map(observations, &elem(&1, 0))}
        end)

      measure_layout("series and source order", columns, n)

      {lex, _} =
        :timer.tc(fn ->
          Orbital.Ccsds.Syntax.Kvn.reduce(bytes, 0, fn _, acc, _ -> acc + 1 end)
        end)

      IO.inspect(%{
        epoch_parts_us_per_obs: us / n,
        group_us_per_obs: group_us / n,
        kvn_tokenizer_us_per_obs: lex / n
      })
    end
  end

  # The tracking writer emits one tag or complete leaf per line.
  defp indent("", _, acc), do: acc

  defp indent(bytes, depth, acc) do
    [line, rest] = :binary.split(bytes, "\n")
    level = if match?("</" <> _, line), do: depth - 1, else: depth

    next =
      if match?("<" <> _, line) and not match?("<?" <> _, line) and
           :binary.match(line, "</") == :nomatch, do: level + 1, else: level

    indent(rest, next, <<acc::binary, :binary.copy("  ", level)::binary, line::binary, "\n">>)
  end

  def decode_file(path, mode) do
    input = if mode == "decode", do: File.read!(path), else: File.stream!(path, 65_536)
    :erlang.garbage_collect()

    {us, {:ok, result}} =
      :timer.tc(fn ->
        case mode do
          "decode" -> Tdm.decode(input)
          "file" -> Tdm.decode_file(path)
          "reduce" -> Tdm.reduce(input, 0, &count/2)
          "stream" -> {:ok, Enum.reduce(Tdm.stream(input), 0, &count/2)}
        end
      end)

    n =
      case result do
        %Tdm{segments: segments} -> Enum.sum(Enum.map(segments, &length(&1.observations)))
        n -> n
      end

    IO.inspect(%{
      mode: mode,
      input_bytes: File.stat!(path).size,
      observations: n,
      decode_us_per_obs: us / n
    })
  end

  defp count({:observations, _, rows}, n), do: n + length(rows)
  defp count(_, n), do: n

  # Keep serialization out of the timed and peak-memory runs.
  def digest(path) do
    {:ok, msg} = Tdm.decode_file(path)
    bytes = :erlang.term_to_binary(msg, [:deterministic])
    IO.puts(Base.encode16(:crypto.hash(:sha256, bytes), case: :lower))
  end

  defp measure_layout(label, term, n),
    do:
      IO.puts(
        "#{label} flat bytes/obs #{:erts_debug.flat_size(term) * :erlang.system_info(:wordsize) / n}"
      )
end

defmodule CdmBench do
  def run do
    directory = Path.expand("../../orbital_ccsds/dev", __DIR__)
    Code.require_file("cdm_examples.exs", directory)

    for name <- ~w(b1c2-2.kvn b1c2-4.xml p11-2.kvn p11-4.xml) do
      bytes = apply(CdmExamples, :repaired, [name])
      {:ok, msg} = Orbital.Ccsds.decode(bytes)
      format = if String.ends_with?(name, "xml"), do: :xml, else: :kvn

      for {op, f} <- [
            decode: fn -> Orbital.Ccsds.decode(bytes) end,
            encode: fn -> Orbital.Ccsds.Cdm.encode(msg, format: format) end
          ] do
        sample(f)
        times = for _ <- 1..5, do: sample(f)

        IO.inspect(%{
          example: name,
          operation: op,
          us_per_message: Enum.at(Enum.sort(times), 2),
          words: :erts_debug.size(msg)
        })
      end
    end
  end

  defp sample(f) do
    {us, :ok} = :timer.tc(fn -> Enum.each(1..1000, fn _ -> {:ok, _} = f.() end) end)
    us / 1000
  end
end

defmodule OcmBench do
  alias Orbital.Ccsds.{Ocm, Oem, Header, Epoch}
  @origin "2000-01-01T12:00:00"
  @pv [7000.0, 0.0, 0.0, 0.0, 7.5, 0.0]
  def generate(path, n, format, kind) do
    fmt = if format == "kvn", do: :kvn, else: :xml
    h = %Header{creation_date: @origin, originator: "BENCH"}
    # Encode one template row and substitute bounded batches at its location.
    {front, back} =
      case kind do
        "oem" ->
          m = %{
            "OBJECT_NAME" => "TEST",
            "OBJECT_ID" => "1998-067A",
            "CENTER_NAME" => "EARTH",
            "REF_FRAME" => "EME2000",
            "TIME_SYSTEM" => "UTC",
            "START_TIME" => @origin,
            "STOP_TIME" => date(n - 1)
          }

          samples = for i <- [0, n - 1], do: List.to_tuple([date(i) | @pv])

          {:ok, s} =
            Oem.encode(%Oem{header: h, segments: [Oem.Segment.new!(m, samples)]},
              format: fmt
            )

          [a, b] = String.split(s, if(fmt == :kvn, do: "META_STOP\n", else: "<data>\n"))

          {a <> if(fmt == :kvn, do: "META_STOP\n", else: "<data>\n"),
           if(fmt == :xml, do: "</data>" <> List.last(String.split(b, "</data>")), else: "")}

        _ ->
          block = %Orbital.Ccsds.Ndm.Comprehensive.Block{
            kind: :trajectory,
            fields: %{"TRAJ_REF_FRAME" => "EME2000"},
            rows: [List.to_tuple([0.0 | @pv])]
          }

          cov = %Orbital.Ccsds.Ndm.Comprehensive.Block{
            kind: :covariance,
            rows: [List.to_tuple([0.0 | List.duplicate(0.0, 21)])]
          }

          msg = %Ocm{
            header: h,
            metadata: %{"EPOCH_TZERO" => @origin},
            trajectories: if(kind == "cov", do: [], else: [block]),
            covariances: if(kind in ["ocm", "absolute"], do: [], else: [cov])
          }

          {:ok, s} = Ocm.encode(msg, format: fmt)
          {s, nil}
      end

    File.open!(path, [:write, :binary], fn io ->
      if back do
        IO.binwrite(io, front)
        rows(io, n, format, "oem")
        IO.binwrite(io, back)
      else
        for line <- String.split(front, "\n", trim: true) do
          cond do
            String.starts_with?(line, ["0.0 7", "<trajLine>"]) ->
              rows(io, n, format, "traj", kind == "absolute")

            String.starts_with?(line, ["0.0 0.0", "<covLine>"]) ->
              rows(io, n, format, "cov")

            true ->
              IO.binwrite(io, [line, "\n"])
          end
        end
      end
    end)
  end

  defp date(i),
    do: Epoch.format(Orbital.Foundation.Epoch.new!(i, :utc), 0) |> String.trim_trailing("Z")

  defp rows(io, n, format, kind, absolute \\ false) do
    values =
      if kind == "cov",
        do: for(i <- 0..5, j <- 0..i, do: if(i == j, do: 1.0, else: 0.0)),
        else: @pv

    data = Enum.map_join(values, " ", &to_string/1)

    for base <- 0..(n - 1)//1024 do
      lines =
        for i <- base..min(base + 1023, n - 1) do
          tag = if absolute or kind == "oem", do: date(i), else: "#{i}.0"

          cond do
            format == "kvn" ->
              [tag, " ", data, "\n"]

            kind == "oem" ->
              [
                "<stateVector>\n<EPOCH>",
                tag,
                "</EPOCH>\n<X>7000.0</X>\n<Y>0.0</Y>\n<Z>0.0</Z>\n<X_DOT>0.0</X_DOT>\n<Y_DOT>7.5</Y_DOT>\n<Z_DOT>0.0</Z_DOT>\n</stateVector>\n"
              ]

            true ->
              [
                if(format == "indented", do: "          ", else: ""),
                "<",
                kind,
                "Line>",
                tag,
                " ",
                data,
                "</",
                kind,
                "Line>\n"
              ]
          end
        end

      IO.binwrite(io, lines)
    end
  end

  def measure(path, mode, reps) do
    module = if String.contains?(Path.basename(path), "oem"), do: Oem, else: Ocm
    chunks = File.stream!(path, 65536)
    bytes = if mode in ["decode", "encode"], do: File.read!(path)
    fmt = if String.ends_with?(path, "kvn"), do: :kvn, else: :xml

    fun =
      case mode do
        "decode" ->
          fn -> module.decode(bytes) end

        "file" ->
          fn -> module.decode_file(path) end

        "reduce" ->
          fn -> module.reduce(chunks, 0, &count/2) end

        "stream" ->
          fn -> {:ok, Enum.reduce(module.stream(chunks), 0, &count/2)} end

        "encode" ->
          {:ok, msg} = module.decode(bytes)
          fn -> module.encode(msg, format: fmt) end
      end

    if reps > 1, do: fun.()

    times =
      for _ <- 1..reps do
        :erlang.garbage_collect()
        {us, {:ok, result}} = :timer.tc(fun)
        if is_integer(result), do: IO.write("#{result} ")
        us
      end

    IO.puts("#{Path.basename(path)} #{mode} median_us=#{Enum.at(Enum.sort(times), div(reps, 2))}")
  end

  defp count({kind, _, batch}, n) when kind in [:states, :covariances], do: n + batch.count
  defp count({:rows, _, _, rows}, n), do: n + length(rows)
  defp count(_, n), do: n
end

case System.argv() do
  ["ocm", path, n, format, kind]
  when format in ["kvn", "xml", "indented"] and kind in ["ocm", "absolute", "cov", "both", "oem"] ->
    OcmBench.generate(path, String.to_integer(n), format, kind)

  ["ocm-measure", path, mode, reps] ->
    OcmBench.measure(path, mode, String.to_integer(reps))

  ["cdm"] ->
    CdmBench.run()

  ["tdm", n, format] when format in ["kvn", "xml", "indented"] ->
    TdmBench.run(String.to_integer(n), String.to_existing_atom(format), "mixed")

  ["tdm", n, format, mix]
  when format in ["kvn", "xml", "indented"] and mix in ["mixed", "single"] ->
    TdmBench.run(String.to_integer(n), String.to_existing_atom(format), mix)

  ["tdm-decode", path] ->
    TdmBench.decode_file(path, "decode")

  ["tdm-decode", path, mode] when mode in ["decode", "file", "stream", "reduce"] ->
    TdmBench.decode_file(path, mode)

  ["tdm-digest", path] ->
    TdmBench.digest(path)

  [] ->
    CcsdsBench.run()
end
