defmodule OrbitalWorkbench.GroundSitesTest do
  use ExUnit.Case, async: true
  alias OrbitalWorkbench.GroundSites

  test "every catalog site loads with a unique id, a cited source and a known precision" do
    sites = GroundSites.list()
    ids = Enum.map(sites, & &1["id"])
    assert length(Enum.uniq(ids)) == length(ids)

    for s <- sites do
      GroundSites.check!(s)
      assert s["precision"] in ["site", "city"], s["id"]
      assert Enum.all?(s["sources"], &String.starts_with?(&1, "http")), s["id"]

      assert Enum.all?(s["bands"], fn b ->
               is_binary(b["band"]) and b["uplink"] in [true, false, nil] and
                 b["downlink"] in [true, false, nil]
             end),
             s["id"]
    end
  end

  test "known sites are where they should be" do
    svalbard = GroundSites.get("ksat-svalbard-svalsat")
    assert_in_delta svalbard["latitude_deg"], 78.23, 0.05
    assert_in_delta svalbard["longitude_deg"], 15.39, 0.05
    assert GroundSites.uplink?(svalbard) == true
    refute Enum.any?(GroundSites.list(), &String.starts_with?(&1["status"] || "", "retired"))
  end

  test "uplink capability follows the documented band directions" do
    band = fn up -> %{"band" => "S", "uplink" => up, "downlink" => true} end
    assert GroundSites.uplink?(%{"bands" => [band.(false), band.(true)]}) == true
    assert GroundSites.uplink?(%{"bands" => [band.(false)]}) == false
    assert GroundSites.uplink?(%{"bands" => [band.(nil), band.(false)]}) == nil
    assert GroundSites.uplink?(%{"bands" => []}) == nil
  end
end
