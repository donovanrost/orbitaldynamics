defmodule Orbital.OrbitData.GpCatalogTest do
  use ExUnit.Case, async: true
  alias Orbital.OrbitData.Catalog
  @opts [source: "verification"]
  @omm %{format: :omm, namespace: "SATCAT", options: [profile: :gp_producer]}
  @json %{format: :gp_json, namespace: "SATCAT"}
  defp bytes(ext), do: File.read!(Path.join(__DIR__, "fixtures/gp/verification." <> ext))
  defp member(ext), do: {"gp", bytes(ext), if(ext == "json", do: @json, else: @omm)}

  test "same logical snapshot, distinct replay evidence" do
    [kvn, xml, json] =
      for ext <- ~w(kvn xml json) do
        input = [member(ext)]
        assert {:ok, s} = Catalog.ingest(input, @opts)
        assert {:ok, ^s} = Catalog.replay(input, @opts, s.lock)
        assert [%{"message_count" => 3}] = s.report["members"]
        assert {:ok, %{format: :omm, record: 1} = e} = Catalog.fetch(s, {"SATCAT", 28057})
        assert [^e] = Catalog.by_alias(s, {"COSPAR", "2003-049A"})
        s
      end

    for s <- [xml, json] do
      assert Map.take(kvn, [:entries, :aliases, :primary]) ===
               Map.take(s, [:entries, :aliases, :primary])

      assert Map.delete(kvn.report, "members") === Map.delete(s.report, "members")
      assert s.dataset != kvn.dataset
    end

    assert {:error, :catalog_lock_mismatch} = Catalog.replay([member("xml")], @opts, kvn.lock)
    [k] = kvn.report["members"]
    assert k["declaration"]["options"] == %{"profile" => "gp_producer"}

    assert [
             %{"keyword" => "CREATION_DATE", "first_record" => 0, "first_line" => 2, "count" => 3}
             | _
           ] = k["deviations"]

    assert length(k["deviations"]) == 5
    assert length(hd(xml.report["members"])["deviations"]) == 2
    assert hd(json.report["members"])["implied"]["TIME_SYSTEM"] == "UTC"
  end

  test "record exclusion preserves indices, identifiers and diagnostics" do
    [a, b, c] = JSON.decode!(bytes("json"))

    wire =
      JSON.encode!([
        %{a | "OBJECT_ID" => "vendor-03"},
        Map.put(b, "extra", 1),
        Map.delete(c, "OBJECT_ID")
      ])

    assert {:ok, s} = Catalog.ingest([{"gp", wire, @json}], @opts ++ [on_record_error: :exclude])
    assert [%{"field" => "extra", "record" => 1}] = s.report["errors"]
    assert [%{"value" => "vendor-03", "record" => 0}] = s.report["warnings"]
    assert {:ok, %{record: 2, aliases: []}} = Catalog.fetch(s, {"SATCAT", 28129})

    assert [%{"keyword" => "OBJECT_ID", "first_record" => 2, "first_line" => :null}] =
             hd(s.report["members"])["deviations"]

    for {input, reason} <- [
          {[{"gp", JSON.encode!([a, a]), @json}], "duplicate_primary"},
          {[{"gp", wire, %{format: :gp_json, primary: {"LOCAL", "012"}}}], "ambiguous_primary"},
          {[{"gp", bytes("kvn"), Map.delete(@omm, :options)}], "empty_value"}
        ] do
      assert {:error, {:invalid_snapshot, r}} = Catalog.ingest(input, @opts)
      assert hd(r["errors"])["reason"] == reason
    end

    for d <- [Map.put(@json, :options, @omm.options), %{@omm | options: [profile: :other]}] do
      assert {:error, {:invalid_member_declaration, "gp"}} =
               Catalog.ingest([{"gp", wire, d}], @opts)
    end
  end

  test "late document failures discard tentative entries and indices" do
    for ext <- ~w(json xml) do
      {name, wire, decl} = member(ext)
      invalid = {name, wire <> "!", decl}
      assert {:ok, s} = Catalog.ingest([invalid], @opts ++ [on_record_error: :exclude])
      assert s.entries == {} and s.primary == %{} and s.aliases == %{}
      assert [%{"level" => "member"}] = s.report["errors"]
    end
  end

  test "compatible inspection and KVN recovery" do
    kvn = bytes("kvn")
    single = hd(String.split(kvn, "\n\nCCSDS_OMM_VERS"))
    assert {:error, _} = Orbital.OrbitData.inspect_ccsds_omm(single)
    assert {:ok, m} = Orbital.OrbitData.inspect_ccsds_omm(single, @omm.options)
    assert length(m["deviations"]) == 5
    refute Map.has_key?(m, "creation_date")
    broken = String.replace(kvn, "14.3547808", "bad")
    assert {:ok, s} = Catalog.ingest([{"gp", broken, @omm}], @opts ++ [on_record_error: :exclude])
    assert [%{"field" => "MEAN_MOTION", "record" => 1, "line" => line}] = s.report["errors"]
    assert Enum.at(String.split(broken, "\n"), line - 1) =~ "bad"
    assert {:ok, %{record: 2}} = Catalog.fetch(s, {"SATCAT", 28129})
  end
end
