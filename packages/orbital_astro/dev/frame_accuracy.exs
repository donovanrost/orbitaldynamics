alias Orbital.Astro.{EarthOrientation, FrameTransform}
alias EarthOrientation.{CIPTable, Model, Series, Timeline}
alias Orbital.Foundation.{Epoch, Frame}
{:ok, s} = Series.parse(File.read!("test/fixtures/earth_orientation/observed_2024.txt"))
p = Timeline.rotation_parameters(Timeline.nominal(), nil, :position) |> elem(1)

defmodule Maxima do
  def diff({a, b, c}, {x, y, z}), do: max(diff(a, x), max(diff(b, y), diff(c, z)))
  def diff(a, b), do: abs(a - b)
end

for {source, start} <- [
      {p, Epoch.new!(0, :tai)},
      {s, Epoch.new!((60310 - 51544.5) * 86400, :utc)}
    ] do
  {:ok, tl} = Timeline.prepare(source, start, Epoch.add(start, 525_599 * 60))
  {:ok, hour} = CIPTable.build(tl.cip.first_tt_s, tl.cip.last_tt_s, 3600)

  for j <- 0..525_599//4096, reduce: [{0, 0, 0, 0}, {0, 0, 0, 0}] do
    maxima ->
      es = for k <- j..min(j + 4095, 525_599), do: Epoch.add(start, k * 60)

      ts =
        for e <- es,
            into: <<>>,
            do: <<e.seconds::signed-native-64, e.femtoseconds::signed-native-64>>

      {:ok, mat} = FrameTransform.rotations({start.scale, ts}, Frame.gcrf(), Frame.itrf(), tl)

      {out, <<>>} =
        Enum.reduce(es, {maxima, mat}, fn e, {maxima, <<m::binary-size(72), rest::binary>>} ->
          {:ok, tr} = FrameTransform.prepare(Frame.gcrf(), Frame.itrf(), e, tl)

          ^m =
            for row <- Tuple.to_list(tr.matrix),
                x <- Tuple.to_list(row),
                into: <<>>,
                do: <<x::float-native>>

          tt = Epoch.to_seconds(tr.tt)
          {vals, rates} = Model.xys_rates(tt)
          {:ok, params} = Timeline.rotation_parameters(tl, e, :state)
          {:ok, ref} = FrameTransform.prepare(Frame.gcrf(), Frame.itrf(), e, params)

          ms =
            Enum.zip_with([hour, tl.cip], maxima, fn table, {a, b, c, d} ->
              {:ok, {v, r}} = CIPTable.lookup_rates(table, tt)

              {:ok, t} =
                FrameTransform.prepare(Frame.gcrf(), Frame.itrf(), e, {:iers, params, table})

              {max(a, Maxima.diff(vals, v)), max(b, Maxima.diff(rates, r)),
               max(c, Maxima.diff(ref.matrix, t.matrix)), max(d, Maxima.diff(ref.omega, t.omega))}
            end)

          {ms, rest}
        end)

      out
  end
  |> IO.inspect(label: "XYS, rates, composed matrix, omega")
end
