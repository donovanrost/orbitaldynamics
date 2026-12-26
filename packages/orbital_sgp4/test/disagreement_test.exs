defmodule Orbital.Sgp4.DisagreementTest do
  use ExUnit.Case, async: true
  alias Orbital.Foundation.{Epoch, Frame}
  alias Orbital.OrbitData.Catalog
  alias Catalog.{Links, Identity}
  alias Orbital.Sgp4.{Batch, Disagreement}
  @a {"A", "1"}
  @b {"B", "1"}

  defp overlay(members) do
    {:ok, s} = Catalog.ingest(members, source: "test")
    t = Catalog.Entry.epoch(Catalog.entry(s, 0))

    record =
      JSON.encode!(%{
        ids: Enum.map([@a, @b], &Identity.json/1),
        asserted_by: "test",
        source: "test",
        asserted_on: "2024-01-01"
      })

    {:ok, l} = Links.build(s, [{"ids", record}], source: "test", window: {t, Epoch.add(t, 2)})
    {l, t}
  end

  test "native Cartesian states and same-epoch covariance, right minus left" do
    a =
      Application.app_dir(:orbital_orbit_data, "priv/catalog/state.opm")
      |> File.read!()
      |> String.replace("RTN", "GCRF")

    b =
      a
      |> String.replace("X = 7000", "X = 7003")
      |> String.replace("\nY = 0", "\nY = 4")
      |> String.replace("Z_DOT = 0", "Z_DOT = -2", global: false)
      |> String.replace("CX_X = 1", "CX_X = 4")
      |> String.replace("CY_X = 0", "CY_X = 0.5")

    pair = fn bytes ->
      overlay([
        {"a", a, %{format: :opm, primary: @a}},
        {"b", bytes, %{format: :opm, primary: @b}}
      ])
    end

    {l, t} = pair.(b)
    assert {:ok, r} = Disagreement.compare(l, @a, @b, t, frame: Frame.gcrf())
    assert r.state.position_km == {3, 4, 0}
    assert r.state.distance_km == 5

    for {actual, expected} <- [
          {r.state.rtn.velocity_km_s, {0, 0, -2}},
          {r.state.rtn.position_km, {3, 4, 0}}
        ],
        i <- 0..2 do
      assert_in_delta elem(actual, i), elem(expected, i), 1.0e-13
    end

    assert r.covariance.position_km2 == [[3, 0.5, 0], [0.5, 0, 0], [0, 0, 0]]
    assert r.covariance.traces_km2 == {3, 6}
    refute r.covariance.left.attached_to_mean_elements
    refute r.covariance.right.propagated
    assert {:ok, late} = Disagreement.compare(l, @a, @b, Epoch.add(t, 1))
    assert late.covariance.reason == :not_at_epoch
    assert late.covariance.left.offset_s == 1
    assert late.state == {:unavailable, {:not_at_epoch, :not_at_epoch}}
    assert {:error, :outside_window} = Disagreement.compare(l, @a, @b, Epoch.add(t, 3))

    assert {:error, :invalid_comparison_frame} =
             Disagreement.compare(l, @a, @b, t, frame: Frame.itrf())

    assert {:error, :not_linked} = Disagreement.compare(l, @a, @a, t)
    {local, _} = pair.(String.replace(b, "COV_REF_FRAME = GCRF", "COV_REF_FRAME = RTN"))

    assert {:ok, %{covariance: %{reason: :incomparable_frames}}} =
             Disagreement.compare(local, @b, @a, t)
  end

  test "a sampled OEM agrees at its knot and reports its coverage gap" do
    bytes = File.read!(Application.app_dir(:orbital_orbit_data, "priv/catalog/mean.omm"))
    member = {"a", bytes, %{format: :omm, primary: @a}}
    {:ok, s} = Catalog.ingest([member], source: "test")
    t = Catalog.Entry.epoch(Catalog.entry(s, 0))
    {:ok, g} = Batch.grid([t, Epoch.add(t, 1)])
    {:ok, tile} = Batch.propagate_catalog(Catalog.elements(s), 0..0, g)

    [x, y] =
      for <<sample::binary-size(48) <- tile.states>>,
        do: Enum.join(for(<<v::little-float-64 <- sample>>, do: Float.to_string(v)), " ")

    oem = """
    CCSDS_OEM_VERS = 3.0
    CREATION_DATE = 2024-01-02T00:00:05Z
    ORIGINATOR = TEST
    META_START
    OBJECT_NAME = TEST
    OBJECT_ID = 2020-001A
    CENTER_NAME = EARTH
    REF_FRAME = TEME
    TIME_SYSTEM = UTC
    START_TIME = 2024-01-02T00:00:00
    STOP_TIME = 2024-01-02T00:00:01
    INTERPOLATION = LINEAR
    INTERPOLATION_DEGREE = 1
    META_STOP
    2024-01-02T00:00:00 #{x}
    2024-01-02T00:00:01 #{y}
    """

    {l, _} = overlay([member, {"b", oem, %{format: :oem, primary: @b}}])
    assert {:ok, r} = Disagreement.compare(l, @b, @a, t)
    assert r.epochs.delta_s == -5
    assert r.metadata.format == {:oem, :omm}
    assert r.state.distance_km < 1.0e-9
    assert r.state.speed_km_s < 1.0e-12
    assert r.covariance.reason == :missing

    # Linear midpoint error is bounded by max acceleration times h²/8.
    # At about 7000 km, 0.0082 km/s² over one second gives about 0.001 km.
    assert {:ok, mid} = Disagreement.compare(l, @b, @a, Epoch.add(t, 0.5))
    assert mid.state.distance_km > 0 and mid.state.distance_km < 2.0e-3

    assert {:ok, %{state: {:unavailable, {:ok, :coverage_gap}}}} =
             Disagreement.compare(l, @a, @b, Epoch.add(t, 2))
  end
end
