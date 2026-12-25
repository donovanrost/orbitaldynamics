# mix run dev/earth_orientation_series_bench.exs
alias Orbital.Astro.EarthOrientation.{Series, Timeline}
alias Orbital.Astro.FrameTransform
alias Orbital.Foundation.{CentralBody, Epoch, Frame, StateVector}

daily = File.read!("priv/reference_data/finals2000A.daily")
<<_::binary-size(15), fields::binary-size(170), _::binary>> = daily

# Repeat one observed record on consecutive post-leap days for a full-history size workload.
large =
  for day <- 61293..80292, into: "" do
    date = Date.add(~D[1858-11-17], day)
    Calendar.strftime(date, "%y%m%d") <> " #{day}.00" <> fields <> "\n"
  end

# Use the same working heap for each series. Otherwise the size of the
# parser's last collection sets the GC cadence of unrelated lookup trials.
:erlang.process_flag(:min_heap_size, 1_000_000)

median = fn n, fun ->
  fun.()

  runs =
    for _ <- 1..5 do
      :erlang.garbage_collect()

      {us, _} =
        :timer.tc(fn ->
          for _ <- 1..n, reduce: nil do
            _ -> fun.()
          end
        end)

      us / n
    end

  runs |> Enum.sort() |> Enum.at(2)
end

for {name, bytes, opts} <- [
      {:daily, daily, []},
      {:large, large, []},
      {:c04, File.read!("test/fixtures/earth_orientation/c04.txt"), [format: :eop_c04]}
    ] do
  parse = fn ->
    {:ok, s} = Series.parse(bytes, opts)
    s
  end

  s = parse.()
  start = (s.first_mjd + 1 - 51544.5) * 86400
  epochs = for i <- 1..2000, do: Epoch.new!(start + 40 * i, :utc)

  prepare = fn ->
    {:ok, t} = Timeline.prepare(s, hd(epochs), List.last(epochs))
    t
  end

  tl = prepare.()
  frame = Frame.gcrf()
  state = StateVector.new!({7000, 100, 200}, {0, 7.5, 1}, hd(epochs), frame)

  row = fn fun ->
    median.(4, fn -> Enum.each(epochs, fn e -> {:ok, _} = fun.(e) end) end) / length(epochs)
  end

  IO.inspect(
    {name,
     %{
       words: :erts_debug.size(s),
       sigma_bytes: byte_size(Map.get(s, :sigmas) || ""),
       parse_us: median.(if(name == :large, do: 1, else: 50), parse),
       copy_us:
         median.(50, fn ->
           Task.async(fn -> :erlang.phash2(s.first_mjd) + tuple_size(s.columns) + map_size(s) end)
           |> Task.await()
         end),
       prepare_us: median.(5, prepare),
       state_us: row.(fn e -> Series.parameters(s, e, :allow) end),
       position_us: row.(fn e -> Series.lookup(s, e, :allow, :position, nil) end),
       rotation_us: row.(fn e -> Timeline.rotation_at(tl, e, frame) end),
       position_at_us: row.(fn e -> Timeline.position_at(tl, e, frame) end),
       transform_us:
         row.(fn e ->
           FrameTransform.transform(%{state | epoch: e}, Frame.itrf(), CentralBody.earth(), tl)
         end)
     }}
  )
end
