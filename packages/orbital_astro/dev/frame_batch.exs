alias Orbital.Astro.{FrameTransform, EarthOrientation.Series, EarthOrientation.Timeline}
alias Orbital.Foundation.{Epoch, Frame}
{:ok, s} = Series.parse(File.read!("test/fixtures/earth_orientation/observed_2024.txt"))
p = Timeline.rotation_parameters(Timeline.nominal(), nil, :position) |> elem(1)
g = Frame.gcrf()
i = Frame.itrf()
x = {7000.0, 100.0, 200.0}

measure = fn label, n, fun ->
  repeats = max(1, div(2000, n))
  run = fn -> for _ <- 1..repeats, do: fun.() end
  fun.()

  samples =
    for _ <- 1..3 do
      :erlang.garbage_collect()
      elem(:timer.tc(run), 0) / repeats / n
    end

  IO.inspect({label, n, Enum.at(Enum.sort(samples), 1)})
end

for {name, source, start} <- [
      {:fixed, p, Epoch.new!(0, :tai)},
      {:daily, s, Epoch.new!((60310 - 51544.5) * 86400, :utc)}
    ],
    n <- [1, 100, 4096, 525_600] do
  es = for j <- 0..(n - 1), do: Epoch.add(start, j * 60)
  last = List.last(es)
  build = fn -> Timeline.prepare(source, start, last) end
  {:ok, tl} = build.()
  measure.({name, :build}, n, build)

  if System.argv() == ["scalar"] do
    for {tag, policy} <- [
          {:prepared, tl},
          {:exact, if(name == :fixed, do: p, else: %{tl | cip: :exact, corrections: nil})}
        ] do
      measure.({name, tag}, n, fn ->
        Enum.each(es, fn e ->
          {:ok, r} = FrameTransform.prepare(g, i, e, policy)
          FrameTransform.position(r, x)
        end)
      end)
    end
  end

  pack = fn ->
    ts =
      for e <- es,
          into: <<>>,
          do: <<e.seconds::signed-native-64, e.femtoseconds::signed-native-64>>

    xyz =
      for _ <- es,
          into: <<>>,
          do: <<7000.0::float-native, 100.0::float-native, 200.0::float-native>>

    {xyz, {start.scale, ts}}
  end

  apply_batch = fn {xyz, ts} ->
    {:ok, data} = FrameTransform.positions(xyz, ts, g, i, tl)
    data
  end

  input = pack.()
  measure.({name, :pack}, n, pack)
  measure.({name, :packed}, n, fn -> apply_batch.(input) end)

  measure.({name, :inclusive}, n, fn ->
    for <<a::float-native, b::float-native, c::float-native <- apply_batch.(pack.())>>,
      do: {a, b, c}
  end)
end
