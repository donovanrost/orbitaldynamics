defmodule CcsdsBench do
  alias Orbital.Ccsds.{Covariance, Epoch, Header, Oem, Segment}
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
        segments: [%Segment{metadata: meta, samples: samples, covariances: cov}]
      }

      for format <- [:kvn, :xml] do
        {:ok, bytes} = Oem.encode(msg, format: format)
        {:ok, decoded} = Oem.decode(bytes)
        tag = "#{format} rows=#{n} extra=#{extra}"
        measure(tag <> " decode", n, fn -> Oem.decode(bytes) end)
        measure(tag <> " encode", n, fn -> Oem.encode(msg, format: format) end)

        IO.puts(
          "#{tag} sample_words=#{:erts_debug.size(hd(hd(decoded.segments).samples))} decoded_bytes/row=#{:erts_debug.flat_size(decoded) * :erlang.system_info(:wordsize) / n}"
        )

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
    [_, omm] = String.split(File.read!(root), "?>", parts: 2)
    collection = IO.iodata_to_binary(["<ndm>", List.duplicate(omm, 1000), "</ndm>"])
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

CcsdsBench.run()
