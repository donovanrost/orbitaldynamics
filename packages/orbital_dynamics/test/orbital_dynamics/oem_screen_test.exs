defmodule OrbitalDynamics.OemScreenTest do
  use ExUnit.Case, async: true
  alias Orbital.Conjunction.CloseApproach
  alias Orbital.OrbitData.{Catalog, Ephemeris}
  alias Orbital.Sgp4.Batch
  alias Orbital.Foundation.Epoch

  defp arc(a, b, x, vx \\ 1) do
    """
    META_START
    OBJECT_NAME = TEST
    OBJECT_ID = 2020-001A
    CENTER_NAME = EARTH
    REF_FRAME = TEME
    TIME_SYSTEM = UTC
    START_TIME = 2024-01-01T12:00:0#{a}
    STOP_TIME = 2024-01-01T12:00:0#{b}
    INTERPOLATION = LINEAR
    INTERPOLATION_DEGREE = 1
    META_STOP
    2024-01-01T12:00:0#{a} #{x} 1 0 #{vx} 0 0
    2024-01-01T12:00:0#{b} #{x + (b - a) * vx} 1 0 #{vx} 0 0
    """
  end

  test "valid endpoints never bridge a gap or discontinuity, adjacent encounter binds covariance" do
    source =
      """
      CCSDS_OEM_VERS = 3.0
      CREATION_DATE = 2024-01-01T12:00:00Z
      ORIGINATOR = TEST
      """ <>
        arc(0, 1, 6990) <>
        arc(2, 4, 7010) <>
        arc(4, 6, 6999) <>
        """
        COVARIANCE_START
        EPOCH = 2024-01-01T12:00:05
        1
        0 1
        0 0 1
        0 0 0 1
        0 0 0 0 1
        0 0 0 0 0 1
        COVARIANCE_STOP
        """

    gp = File.read!(Application.app_dir(:orbital_orbit_data, "priv/catalog/alpha.tle"))

    {:ok, s} =
      Catalog.ingest(
        [
          {"a", gp, %{format: :tle, namespace: "SATCAT"}},
          {"b", source, %{format: :oem, namespace: "OWNER"}}
        ],
        source: "test"
      )

    block = Catalog.elements(s)
    t = Catalog.Entry.epoch(Catalog.entry(s, 0))
    offsets = [-1, 0, 2, 4, 6, 7]
    {:ok, g} = Batch.grid(Enum.map(offsets, &Epoch.add(t, &1)), catalog: block)
    {:ok, tile} = Batch.propagate_catalog(block, 0..1, g)

    assert %{
             1 => [
               {0, false, []},
               {1, false, [{+0.0, _, 0.5, _}]},
               {2, true, [{+0.0, _, 1.0, _}]},
               {4, false, []}
             ]
           } = tile.breaks

    assert tile.status == <<0, 0, 0, 0, 0, 0, 250, 0, 0, 0, 0, 250>>

    assert binary_part(tile.states, 6 * 48, 48) ==
             :binary.copy(<<0x7FF8000000000000::little-64>>, 6)

    input = Map.merge(tile, %{ids: ["gp", "owner"], radius_km: 0.1})

    for bad <- [%{2 => [1]}, %{1 => [5]}, %{1 => [-1]}, %{1 => [2, 1]}, %{1 => [1, 1]}] do
      assert {:error, :invalid_catalog} = CloseApproach.prepare(%{input | breaks: bad}, offsets)
    end

    {:ok, c} = CloseApproach.prepare(input, offsets)
    track = Tuple.duplicate(Tuple.duplicate({7000.0, 1.0, 0.0}, 4), 5)
    survivors = CloseApproach.cull(c, track, [])
    assert survivors.coverage_gaps == ["owner"]
    assert [{"owner", 3, _}] = survivors.intervals
    assert %{hits: [%{time_s: time}]} = CloseApproach.screen(c, track, survivors)
    assert_in_delta time, 5, 1.0e-9
    {:ok, p} = Catalog.CovariancePolicy.parse(%{"model" => "require_supplied"})

    assert {:supplied, %{frame: "TEME", offset_s: offset}} =
             Catalog.covariance(Catalog.entry(s, 1), p, Epoch.add(t, time))

    assert_in_delta offset, 0, 1.0e-9
    # A break alone is enough to prevent a false clear, even without
    # any nonzero sample status on the grid.
    {:ok, pair_grid} = Batch.grid([t, Epoch.add(t, 2)], catalog: block)
    {:ok, pair} = Batch.propagate_catalog(block, 1..1, pair_grid)
    assert pair.status == <<0, 0>>

    {:ok, prepared} =
      CloseApproach.prepare(Map.merge(pair, %{ids: ["owner"], radius_km: 0.1}), [0, 2])

    one = {elem(track, 0)}
    kept = CloseApproach.cull(prepared, one, [])
    assert %{status: :coverage_gap, hits: []} = CloseApproach.screen(prepared, one, kept)

    {:ok, g} = Batch.grid(List.duplicate(t, 32768) ++ [Epoch.add(t, 2)], catalog: block)

    assert {:ok, %{breaks: %{0 => [{32767, false, [_]}]}}} =
             Batch.propagate_catalog(block, 1..1, g)
  end

  defp block(arcs) do
    source =
      """
      CCSDS_OEM_VERS = 3.0
      CREATION_DATE = 2024-01-01T12:00:00Z
      ORIGINATOR = TEST
      """ <> arcs

    {:ok, s} =
      Catalog.ingest([{"oem", source, %{format: :oem, namespace: "OWNER"}}], source: "test")

    Catalog.elements(s)
  end

  defp epoch(t) do
    {:ok, origin} = Orbital.Ccsds.Epoch.to_epoch("2024-01-01T12:00:00", "UTC")
    Epoch.add(origin, t)
  end

  defp tile(block, times, opts \\ []) do
    {:ok, g} = Batch.grid(Enum.map(times, &epoch/1), [catalog: block] ++ opts)
    {:ok, tile} = Batch.propagate_catalog(block, 0..0, g)
    tile
  end

  defp track(times, z) do
    pv = fn t -> {{7000.0, 1 + 0.01 * (t - 4) ** 2, z}, {0.0, 0.02 * (t - 4), 0.0}} end

    Enum.zip_with(times, tl(times), fn a, b -> CloseApproach.segment(pv.(a), pv.(b), b - a) end)
    |> List.to_tuple()
  end

  defp screen(tile, times) do
    input = Map.merge(tile, %{ids: ["owner"], radius_km: 0.02})
    {:ok, c} = CloseApproach.prepare(input, times)
    nominal = track(times, 2.0)
    actual = track(times, 0.0)
    kept = CloseApproach.cull(c, nominal, [actual])
    {kept.coverage_gaps, CloseApproach.screen(c, actual, kept)}
  end

  test "both sides of a velocity jump agree with separately screened arcs" do
    for {x, side} <- [{7000.1, :before}, {6999.9, :after}] do
      left = arc(0, 4, x - 4, 1)
      right = arc(4, 8, x, 3)
      both = block(left <> right)
      {single, grid} = if side == :before, do: {left, [0, 4]}, else: {right, [4, 8]}
      {[], %{hits: [expected]}} = screen(tile(block(single), grid), grid)
      assert abs(expected.time_s - 4) < 0.11
      assert expected.time_s < 4 == (side == :before)

      for times <- [[0, 4, 8], [0, 8]] do
        data = tile(both, times)
        assert {[], %{status: :conflict, hits: [hit]}} = screen(data, times)
        assert_in_delta hit.time_s, expected.time_s, 1.0e-8
        assert_in_delta hit.miss_km, expected.miss_km, 1.0e-8
      end
    end
  end

  test "embedded segments, partial coverage and conflicts next to gaps" do
    data = block(arc(1, 3, 6980) <> arc(3, 5, 6999) <> arc(6, 7, 7010))
    t = tile(data, [0, 8])
    assert t.status == <<250, 250>>
    assert %{0 => [{0, false, [_, _, _]}]} = t.breaks
    assert {["owner"], %{status: :conflict, hits: [hit]}} = screen(t, [0, 8])
    assert_in_delta hit.time_s, 4, 1.0e-8
    assert {["owner"], %{status: :conflict}} = screen(tile(data, [3, 6]), [3, 6])

    full = block(arc(0, 3, 6980) <> arc(3, 5, 6999) <> arc(5, 8, 7010))
    assert {[], %{status: :conflict}} = screen(tile(full, [0, 8]), [0, 8])
    assert {[], %{status: :clear}} = screen(tile(full, [0, 3]), [0, 3])
    assert %{0 => [{2, true, [_, _, _]}]} = tile(full, [8, 0, 0, 8]).breaks
  end

  test "transformed piece endpoints agree with one-sided scalar evaluation" do
    alias Orbital.Astro.EarthOrientation.Parameters
    alias Orbital.Foundation.Frame
    {:ok, p} = Parameters.new(Map.new(Parameters.fields(), &{&1, 0.0}))
    # Both usable bounds fall inside padded histories, away from samples.
    left =
      String.replace(
        arc(0, 5, 6996),
        "INTERPOLATION =",
        "USEABLE_STOP_TIME = 2024-01-01T12:00:04\nINTERPOLATION ="
      )

    right =
      String.replace(
        arc(3, 8, 6997, 3),
        "INTERPOLATION =",
        "USEABLE_START_TIME = 2024-01-01T12:00:04\nINTERPOLATION ="
      )

    block = block(left <> right)
    e = block.ephemerides[0]
    assert Ephemeris.evaluate(e, epoch(0), :left) == Ephemeris.evaluate(e, epoch(0))
    assert Ephemeris.evaluate(e, epoch(4), :right) == Ephemeris.evaluate(e, epoch(4))

    for times <- [[1, 7], [1, 4, 7]] do
      t = tile(block, times, frame: Frame.gcrf(), policy: p)
      [{0, true, pieces}] = t.breaks[0]

      for {a, x, b, y} <- pieces, {u, actual, side} <- [{a, x, :right}, {b, y, :left}] do
        at = epoch(1 + u * (Enum.at(times, 1) - 1))
        {:ok, state} = Ephemeris.evaluate(e, at, side)
        assert_rotated(actual, state, at, p)
      end
    end
  end

  test "a long transformed grid reuses dense samples and the same CIP table off grid" do
    alias Orbital.Astro.EarthOrientation.{CIPTable, Parameters}
    alias Orbital.Foundation.Frame

    {:ok, p} = Parameters.new(Map.new(Parameters.fields(), &{&1, 0.0}))
    times = for i <- 0..15, do: 0.25 + i / 2
    block = block(arc(0, 4, 6996) <> arc(4, 8, 7000, 3))
    data = tile(block, times, frame: Frame.gcrf(), policy: p)
    [{7, true, [{_, a, 0.5, left}, {0.5, right, _, b}]}] = data.breaks[0]

    for {i, {position, velocity}} <- [{7, a}, {8, b}] do
      bytes =
        for x <- Tuple.to_list(position) ++ Tuple.to_list(velocity),
            into: <<>>,
            do: <<x::little-float-64>>

      assert bytes == binary_part(data.states, 48 * i, 48)
    end

    tt = fn t ->
      {:ok, instant} = Epoch.convert(epoch(t), :tt, Parameters.time_options(p))
      Epoch.to_seconds(instant)
    end

    {:ok, cip} = CIPTable.build(tt.(hd(times)), tt.(List.last(times)), 3600)
    at = epoch(4)

    for {side, actual} <- [left: left, right: right] do
      {:ok, state} = Ephemeris.evaluate(block.ephemerides[0], at, side)
      assert_rotated(actual, state, at, {:iers, p, cip})
    end
  end

  defp assert_rotated(actual, state, at, policy) do
    {:ok, rotation} =
      Orbital.Astro.FrameTransform.prepare(
        state.frame,
        Orbital.Foundation.Frame.gcrf(),
        at,
        policy
      )

    expected =
      Orbital.Astro.FrameTransform.apply(rotation, state.position_km, state.velocity_km_s)

    for {i, tol} <- [{0, 1.0e-8}, {1, 1.0e-10}], k <- 0..2 do
      z = elem(elem(expected, i), k)
      assert_in_delta elem(elem(actual, i), k), z, tol + 1.0e-12 * abs(z)
    end
  end

  test "elapsed TAI fractions include the inserted UTC second" do
    arcs =
      (arc(0, 1, 6999) <> arc(1, 3, 7000, 3))
      |> String.replace("2024-01-01T12:00:00", "2016-12-31T23:59:59")
      |> String.replace("2024-01-01T12:00:01", "2016-12-31T23:59:60")
      |> String.replace("2024-01-01T12:00:03", "2017-01-01T00:00:01")

    block = block(arcs)
    {:ok, t} = Orbital.Ccsds.Epoch.to_epoch("2016-12-31T23:59:59", "UTC")
    {:ok, grid} = Batch.grid([t, Epoch.add(t, 2)], catalog: block)
    {:ok, tile} = Batch.propagate_catalog(block, 0..0, grid)
    assert %{0 => [{0, true, [{_, _, u, _}, {u, _, _, _}]}]} = tile.breaks
    assert u == 1 / 3
  end

  test "one femtosecond of missing coverage survives identical rounded fractions" do
    first = arc(0, 4, 6900) |> String.replace("12:00:00", "11:59:06")
    second = arc(4, 6, 7100) |> String.replace("12:00:04", "12:00:04.000000000000001")
    times = [-54, 6]
    data = tile(block(first <> second), times)
    assert %{0 => [{0, false, [{_, _, u, _}, {u, _, _, _}]}]} = data.breaks
    assert {["owner"], %{status: :coverage_gap}} = screen(data, times)
  end

  test "a failed sample never suppresses a valid adjacent piece" do
    block = block(arc(0, 3, 6990) <> arc(3, 6, 6999))
    e = block.ephemerides[0]
    {first, second} = e.segments
    # Inject a non-finite packed coordinate after ingestion to exercise status 251.
    {batch} = first.states.batches
    <<_::64, tail::binary>> = batch.data
    invalid = %{batch | data: <<0x7FF8000000000000::64, tail::binary>>}
    bad = put_in(first.states.batches, {invalid})
    data = tile(%{block | ephemerides: %{0 => %{e | segments: {bad, second}}}}, [0, 6])
    assert data.status == <<251, 0>>
    assert %{0 => [{0, false, [{0.5, _, 1.0, _}]}]} = data.breaks
    assert {["owner"], %{status: :conflict}} = screen(data, [0, 6])
  end
end
