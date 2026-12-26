defmodule OrbitalDynamics.LinksScreenTest do
  use ExUnit.Case, async: true
  alias Orbital.OrbitData.Catalog
  alias Catalog.Links
  alias Orbital.Sgp4.Batch
  alias Orbital.Conjunction.CloseApproach
  alias Orbital.Studies.DatasetLock
  alias Orbital.Foundation.Epoch

  defp member(ns, stop) do
    bytes = """
    CCSDS_OEM_VERS = 3.0
    CREATION_DATE = 2024-01-01T00:00:00Z
    ORIGINATOR = TEST
    META_START
    OBJECT_NAME = TEST
    OBJECT_ID = 2020-001A
    CENTER_NAME = EARTH
    REF_FRAME = TEME
    TIME_SYSTEM = UTC
    START_TIME = 2024-01-01T00:00:00
    STOP_TIME = 2024-01-01T00:00:0#{stop}
    INTERPOLATION = LINEAR
    INTERPOLATION_DEGREE = 1
    META_STOP
    2024-01-01T00:00:00 6999 1 0 1 0 0
    2024-01-01T00:00:0#{stop} #{6999 + stop} 1 0 1 0 0
    """

    {ns, bytes, %{format: :oem, primary: {ns, "1"}}}
  end

  defp line(a, b, valid \\ %{}) do
    JSON.encode!(%{
      ids: Enum.map([a, b], &%{namespace: &1, value: "1"}),
      asserted_by: "test",
      source: "test",
      asserted_on: "2024-01-01",
      valid: valid
    })
  end

  defp screen(l, epochs) do
    {:ok, sel} = Links.screening(l, epochs)
    {:ok, g} = Batch.grid(epochs, catalog: sel.elements)
    {:ok, tile} = Batch.propagate_catalog(sel.elements, 0..(length(sel.ids) - 1), g)
    input = Map.merge(tile, %{ids: sel.ids, selection: sel.selection, radius_km: 0.1})
    {:ok, c} = CloseApproach.prepare(input, [0, 2])
    track = {Tuple.duplicate({7000.0, 1.0, 0.0}, 4)}
    survivors = CloseApproach.cull(c, track, [])
    result = CloseApproach.screen(c, track, survivors)
    {Enum.map(result.hits, & &1.id), survivors.coverage_gaps}
  end

  test "self and duplicate secondary hits require explicit exclusions, sparse breaks stay aligned" do
    {:ok, s} =
      Catalog.ingest([member("A", 2), member("B", 2), member("C", 2), member("D", 1)],
        source: "test"
      )

    {:ok, t} = Orbital.Ccsds.Epoch.to_epoch("2024-01-01T00:00:00", "UTC")
    epochs = [t, Epoch.add(t, 2)]
    opts = [source: "test", window: {t, List.last(epochs)}, primary: {"SELF", "1"}]
    cross = [{"cross", line("SELF", "A") <> "\n" <> line("B", "C")}]
    {:ok, all} = Links.build(s, cross, opts)
    assert {["A:1", "B:1", "C:1", "D:1"], ["D:1"]} == screen(all, epochs)
    policy = %{"exclude_primary" => true, "representatives" => ["C"]}
    {:ok, chosen} = Links.build(s, cross, [policy: policy] ++ opts)
    assert {["C:1", "D:1"], ["D:1"]} == screen(chosen, epochs)
    assert :ok == DatasetLock.verify([s.lock, chosen.lock], [chosen.lock, s.lock])

    assert {:error, {:dataset_selection_mismatch, _, _, _, _}} =
             DatasetLock.verify([all.lock], [chosen.lock])

    assert {:error, :outside_window} = Links.screening(chosen, [t, Epoch.add(t, 3)])
    limited = [{"cross", line("SELF", "A", %{"until" => "2024-01-01T00:00:01Z"})}]
    {:ok, partial} = Links.build(s, limited, [policy: policy] ++ opts)
    assert screen(partial, epochs) == screen(all, epochs)
    {:ok, one} = Catalog.ingest([member("A", 2)], source: "test")
    {:ok, empty} = Links.build(one, cross, [policy: policy] ++ opts)
    assert {:error, :empty_selection} = Links.screening(empty, epochs)
  end
end
