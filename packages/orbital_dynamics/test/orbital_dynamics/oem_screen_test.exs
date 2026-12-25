defmodule OrbitalDynamics.OemScreenTest do
  use ExUnit.Case, async: true
  alias Orbital.Conjunction.CloseApproach
  alias Orbital.OrbitData.Catalog
  alias Orbital.Sgp4.Batch
  alias Orbital.Foundation.Epoch

  defp arc(a, b, x) do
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
    2024-01-01T12:00:0#{a} #{x} 1 0 1 0 0
    2024-01-01T12:00:0#{b} #{x + b - a} 1 0 1 0 0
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
    assert tile.breaks == %{1 => [1, 2]}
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
    assert {:ok, %{breaks: %{0 => [32767]}}} = Batch.propagate_catalog(block, 1..1, g)
  end
end
