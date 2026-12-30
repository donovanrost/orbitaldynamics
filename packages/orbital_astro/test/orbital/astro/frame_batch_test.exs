defmodule Orbital.Astro.FrameBatchTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{EarthOrientation, FrameTransform}
  alias EarthOrientation.{Series, Timeline}
  alias FrameTransform.{Tree, Kinematic}
  alias Orbital.Foundation.{Epoch, Frame}
  @g Frame.gcrf()
  @i Frame.itrf()
  @j Frame.earth_inertial_j2000()

  defp times([e | _] = epochs) do
    {e.scale,
     for(
       t <- epochs,
       into: <<>>,
       do: <<t.seconds::signed-native-64, t.femtoseconds::signed-native-64>>
     )}
  end

  defp pack({x, y, z}), do: <<x::float-native, y::float-native, z::float-native>>

  defp compare(tl, epochs) do
    ts = times(epochs)
    rows = Enum.with_index(epochs, fn e, j -> {e, {7000.0 + j, -20.1, j * 0.25}} end)
    xyz = for {_, v} <- rows, into: <<>>, do: pack(v)

    for {a, b} <- [{@g, @i}, {@i, @g}, {@j, @i}, {@i, @j}] do
      transforms =
        for {e, v} <- rows do
          {:ok, r} = Tree.scalar(a, b, e, tl)
          assert {:ok, ^r} = FrameTransform.prepare(a, b, e, tl)
          {r, v}
        end

      expected = for {r, v} <- transforms, into: <<>>, do: pack(FrameTransform.position(r, v))

      matrices =
        for {r, _} <- transforms, row <- Tuple.to_list(r.matrix), into: <<>>, do: pack(row)

      velocity = {-0.25, 7.5, 0.021}
      states = for {_, v} <- transforms, into: <<>>, do: pack(v) <> pack(velocity)

      reference =
        for {tr, v} <- transforms, into: <<>> do
          {p, u} = FrameTransform.apply(tr, v, velocity)
          pack(p) <> pack(u)
        end

      assert {:ok, ^reference} = FrameTransform.states(states, ts, a, b, tl)
      assert {:ok, ^expected} = FrameTransform.positions(xyz, ts, a, b, tl)
      assert {:ok, ^matrices} = FrameTransform.rotations(ts, a, b, tl)
    end
  end

  test "negative TT, exact knots, duplicates, disorder, multiple chunks and closed spans" do
    a = Epoch.new!(-20000, :tt)
    b = Epoch.new!(20000, :tt)
    {:ok, tl} = Timeline.prepare(:nominal, a, b)
    es = for j <- 0..4100, do: Epoch.new!(j * 7.25 - 16000, :tt)
    compare(tl, [b, a, b, Epoch.new!(0, :tt), Epoch.new!(-14400, :tt) | es])

    for e <- [Epoch.add(a, -0.001), Epoch.add(b, 0.001)] do
      assert {:error, {{:unsupported_time, :outside_cip_table}, 1}} =
               FrameTransform.rotations(times([a, e]), @g, @i, tl)
    end

    for scale <- [:tai, :utc, :tdb, :gps] do
      compare(tl, [Epoch.new!(-123.456, scale), Epoch.new!(0, scale)])
    end
  end

  defp series(file, opts \\ []) do
    {:ok, s} = Series.parse(File.read!("test/fixtures/earth_orientation/#{file}.txt"))
    a = Epoch.new!((s.first_mjd - 51544.5) * 86400, :utc)
    b = Epoch.new!((s.last_mjd - 51544.5) * 86400, :utc)
    {:ok, tl} = Timeline.prepare(s, a, b, opts)
    {tl, a, b}
  end

  test "daily brackets, absent offsets, prediction transitions and split leap seconds" do
    for file <- ["leap", "prediction", "absent"] do
      {tl, a, b} = series(file)

      for scale <- [:utc, :tai, :tt] do
        first = Epoch.convert!(a, scale)
        last = Epoch.convert!(b, scale)

        es =
          for j <- 0..(tl.source.last_mjd - tl.source.first_mjd - 1),
              dt <- [0, 0.001, 43123.456, 86399.999],
              do: Epoch.convert!(Epoch.add(a, j * 86400 + dt), scale)

        compare(tl, [last, Epoch.add(last, 0, -1), Epoch.add(first, 0, 1) | es])

        for e <- [Epoch.add(first, 0, -1), Epoch.add(last, 0, 1)] do
          {:error, reason} = FrameTransform.prepare(@g, @i, e, tl)
          assert {:error, {^reason, 1}} = FrameTransform.rotations(times([first, e]), @g, @i, tl)
        end
      end
    end

    {tl, a, _} = series("leap")
    midnight = Epoch.convert!(Epoch.add(a, 3 * 86400), :tai)
    compare(tl, [Epoch.add(midnight, -1), Epoch.add(midnight, -0.5), midnight])
  end

  test "observed-only intervals match scalar status and rate support" do
    for file <- ["leap", "prediction", "absent"] do
      {tl, a, _} = series(file, predicted: :reject)

      for scale <- [:utc, :tai, :tt],
          j <- 0..(tl.source.last_mjd - tl.source.first_mjd - 1),
          dt <- [0, 0.001, 43123.456, 86399.999] do
        e = Epoch.convert!(Epoch.add(a, j * 86400 + dt), scale)

        case FrameTransform.prepare(@g, @i, e, tl) do
          {:ok, _} ->
            compare(tl, [e])

          {:error, reason} ->
            assert {:error, {^reason, 0}} = FrameTransform.rotations(times([e]), @g, @i, tl)

            assert {:error, {^reason, 0}} =
                     FrameTransform.positions(pack({7000, 0, 0}), times([e]), @g, @i, tl)
        end
      end
    end
  end

  test "observed-only policy uses the exact epoch even when projected seconds coincide" do
    {tl, a, _} = series("prediction", predicted: :reject)

    for j <- 1..12, fs <- [-1, 0, 1] do
      e = Epoch.add(a, j * 86400, fs)

      case FrameTransform.prepare(@g, @i, e, tl) do
        {:ok, _} ->
          compare(tl, [e])

        {:error, reason} ->
          assert {:error, {^reason, 0}} = FrameTransform.rotations(times([e]), @g, @i, tl)
      end
    end
  end

  test "subdaily support is independent of span at a TT knot" do
    {tl, a, _} = series("leap")
    tt = Epoch.convert!(a, :tt)
    knot = Epoch.new!(tt.seconds + 1800 - rem(tt.seconds, 1800), :tt)

    for delta <- [-1, 0, 1] do
      e = Epoch.add(knot, 0, delta)
      {:ok, one} = Timeline.prepare(tl.source, e, e)

      assert FrameTransform.rotations(times([e]), @g, @i, one) ==
               FrameTransform.rotations(times([e]), @g, @i, tl)

      compare(one, [e])
    end
  end

  test "nonzero fixed EOP and a failure beyond the first chunk" do
    {:ok, p} =
      EarthOrientation.Parameters.new(%{
        ut1_utc_s: -0.227934,
        xp_arcsec: 0.15,
        yp_arcsec: -0.21,
        dx_mas: 0.2,
        dy_mas: -0.1,
        lod_s: 0.001
      })

    a = Epoch.new!(800_000_000, :tai)
    {:ok, tl} = Timeline.prepare(p, a, Epoch.add(a, 10))

    for scale <- [:utc, :tai, :tt, :ut1] do
      es =
        for dt <- [1, 1.0000001, 1.001, 3.7],
            do:
              Epoch.convert!(Epoch.add(a, dt), scale, EarthOrientation.Parameters.time_options(p))

      compare(tl, es)
    end

    es = List.duplicate(a, 4096) ++ [Epoch.add(a, 11)]

    assert {:error, {{:unsupported_time, :outside_cip_table}, 4096}} =
             FrameTransform.rotations(times(es), @g, @i, tl)
  end

  test "native eligibility distinguishes TDB from replay and requires a prepared CIO grid" do
    {tl, a, _} = series("leap")

    for scale <- [:tai, :tt, :utc, :tdb], {from, to} <- [{@j, @i}, {@i, @g}] do
      e = Epoch.convert!(Epoch.add(a, 43210), scale)
      assert {:ok, tr} = Kinematic.prepare(from, to, e, tl)
      assert {:ok, ^tr} = Tree.scalar(from, to, e, tl)
      assert is_nil(Kinematic.prepare(from, to, e, %{tl | cip: :exact}))
      assert is_nil(Kinematic.prepare(from, to, %{e | scale: :ut1}, tl))
      assert is_nil(Kinematic.prepare(from, to, e, {:fk5, tl, :none}))
    end

    {:ok, p, _} = Timeline.parameters(tl, a)
    assert :unsupported = Kinematic.motion(%{p | ut1_tai: -37.2})
  end

  test "state replay keeps unsupported scales, row order and the first diagnostic" do
    a = Epoch.new!(0, :tdb)
    {:ok, tl} = Timeline.prepare(:nominal, a, Epoch.add(a, 60))
    row = pack({7000, 0, 0}) <> pack({0, 7.55, 0})
    bad = pack({7000, 0, 0}) <> <<0x7FF8000000000000::native-64, 0::128>>
    es = List.duplicate(a, 4097) ++ [Epoch.add(a, 61)]
    rows = :binary.copy(row, 4096) <> bad <> row

    assert {:error, {:non_finite_state, 4096}} =
             FrameTransform.states(rows, times(es), @j, @i, tl)

    assert {:error, {{:unsupported_time, :outside_cip_table}, 4097}} =
             FrameTransform.states(:binary.copy(row, 4098), times(es), @j, @i, tl)

    assert {:error, {:invalid_batch_length, 1}} =
             FrameTransform.states(row, times([a, a]), @i, @j, tl)

    assert {:ok, <<>>} = FrameTransform.states(<<>>, {:tt, <<>>}, @i, @j, tl)

    assert {:error, {:unsupported_frame_pair, 0}} =
             FrameTransform.states(row, times([a]), Frame.teme(), @i, tl)

    for scale <- [:gps, :tcg, :tcb, :tdb] do
      compare(tl, [Epoch.convert!(Epoch.add(a, 10), scale)])
    end
  end

  test "isolated observed node cannot supply a rate under reject" do
    [_ | lines] =
      File.read!("test/fixtures/earth_orientation/prediction.txt") |> String.split("\n")

    {:ok, s} = Series.parse(Enum.join(lines, "\n"))
    a = Epoch.new!((s.first_mjd - 51544.5) * 86400, :utc)
    {:ok, tl} = Timeline.prepare(s, a, a, predicted: :reject)

    assert {:error, {:unavailable_eop_rate, 0}} =
             FrameTransform.states(<<0::384>>, times([a]), @g, @i, tl)
  end

  test "mixed study bounds keep the source clock and replay the first invalid label" do
    a = Epoch.new!(536_500_799, :utc)
    b = Epoch.add(a, 1)

    es =
      for i <- 0..255,
          do:
            Epoch.convert!(
              if(rem(i, 2) == 0, do: a, else: b),
              Enum.at([:tai, :tt, :utc, :tdb], rem(i, 4))
            )

    assert Timeline.prepare_epochs(:nominal, es, []) ==
             Timeline.prepare_epochs(:nominal, Enum.take(es, 4), [])

    invalid = %{a | femtoseconds: -1}

    assert Timeline.prepare_epochs(:nominal, es ++ [invalid, Epoch.new!(0, :ut1)], []) ==
             Timeline.prepare_epochs(:nominal, [invalid], [])
  end

  test "invalid inputs report the first failing row" do
    a = Epoch.new!(0, :tai)
    {:ok, tl} = Timeline.prepare(:nominal, a, a)
    assert {:ok, <<>>} = FrameTransform.positions(<<>>, {:tai, <<>>}, @g, @i, tl)

    assert {:error, {:prepared_timeline_required, 0}} =
             FrameTransform.rotations(times([a]), @g, @i, Timeline.nominal())

    assert {:error, {:invalid_batch_length, 1}} =
             FrameTransform.positions(<<0::192>>, times([a, a]), @g, @i, tl)

    assert {:error, {:invalid_epoch, 0}} =
             FrameTransform.rotations({:tai, <<0::64, -1::signed-native-64>>}, @g, @i, tl)

    bad = <<0::192, 0x7FF8000000000000::native-64, 0::128>>

    assert {:error, {:non_finite_position, 1}} =
             FrameTransform.positions(bad, times([a, a]), @g, @i, tl)
  end
end
