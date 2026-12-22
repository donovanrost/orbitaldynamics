defmodule Orbital.MissionReference.ServiceProfileTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionReference.{ConstellationScaling, ReferenceMission}
  alias ReferenceMission.{Coverage, ServiceProfile}
  alias Orbital.Reflector.Models.Illumination

  defp day(n) do
    {m, _} = ConstellationScaling.fleet_day_inputs!("illumination", 1, n, 1, "all-day")
    m
  end

  test "the shipped definitions have known units, positive levels and traceable assumptions" do
    c = ServiceProfile.load!()
    assert map_size(c["profiles"]) == 9

    for n <- [3, 5] do
      assert c["profiles"]["area-work-#{n}fc"]["target"]["value"] == n / (0.3048 * 0.3048)
    end

    for invalid <- [
          put_in(c, ~w(profiles search-10 target unit), "fc"),
          put_in(c, ~w(profiles search-10 target value), 0),
          put_in(c, ~w(profiles search-10 basis interval), "unknown"),
          pop_in(c, ~w(profiles search-10 basis target)) |> elem(1),
          put_in(c, ~w(profiles event-sport rule event), "noon"),
          put_in(c, ~w(profiles event-sport handover_overlap_s), -1),
          put_in(c, ~w(efficacy band_lm_per_w), [100, 70]),
          put_in(c, ~w(efficacy basis), ["unknown"])
        ] do
      assert_raise ArgumentError, fn -> ServiceProfile.validate_catalog!(invalid) end
    end

    for mix <- [
          [],
          [{"bad", 1}],
          [{"search-10", 0}],
          [{"search-10", 1.5}],
          [{"search-10", 1}, {"search-10", 1}]
        ] do
      assert_raise ArgumentError, fn -> ServiceProfile.selection!(c, mix) end
    end

    assert_raise ArgumentError, fn ->
      ServiceProfile.selection!(c, [{"search-10", 1}], luminous_efficacy: 0)
    end
  end

  test "selection identity covers the actual definitions, sources, weights and overrides" do
    catalog = ServiceProfile.load!()
    mix = [{"pv-100-1h", 1}, {"search-10", 2}]
    s = ServiceProfile.selection!(catalog, mix)
    assert s["sha256"] == Orbital.Artifact.Encoding.content_digest(Map.delete(s, "sha256"))
    assert s["references"]["matrix"] =~ "61853"
    refute Map.has_key?(s["profiles"], "event-sport")

    for other <- [
          ServiceProfile.selection!(catalog, Enum.reverse(mix)),
          ServiceProfile.selection!(catalog, [{"pv-100-1h", 2}, {"search-10", 2}]),
          ServiceProfile.selection!(catalog, mix, best_effort: true),
          ServiceProfile.selection!(catalog, mix, luminous_efficacy: 70),
          ServiceProfile.selection!(
            put_in(catalog, ~w(profiles pv-100-1h target value), 101),
            mix
          ),
          ServiceProfile.selection!(put_in(catalog, ~w(references matrix), "new basis"), mix)
        ] do
      refute s["sha256"] == other["sha256"]
    end
  end

  test "zero-based weighted assignments survive reordering, conversions and rejected sites" do
    m = day(24)

    for weight <- [1, 2] do
      mix = [{"pv-100-1h", weight}, {"search-10", 1}]
      resolved = ServiceProfile.resolve!(m, 7100, mix)
      reversed = ServiceProfile.resolve!(Map.update!(m, "requests", &Enum.reverse/1), 7100, mix)
      assert resolved["requests"] == Enum.reverse(reversed["requests"])

      assert resolved["demand_distribution"]["rejected"] ==
               Enum.reverse(reversed["demand_distribution"]["rejected"])

      for q <- resolved["requests"] do
        "site-" <> i = q["target"]["id"]
        service = q["parameters"]["site_service"]
        pv = rem(String.to_integer(i), weight + 1) < weight
        assert service["coverage"]["profile_id"] == if(pv, do: "pv-100-1h", else: "search-10")
        assert service["target"]["value"] == if(pv, do: 100, else: 10 / 98)
      end

      for {id, _} <- mix do
        lats =
          for q <- resolved["requests"],
              q["parameters"]["site_service"]["coverage"]["profile_id"] == id,
              do: q["target"]["latitude_deg"]

        assert Enum.min(lats) < 0 and Enum.max(lats) > 0
      end

      assert [%{"site" => %{"id" => "site-0"}, "coverage" => %{"profile_id" => "pv-100-1h"}} | _] =
               resolved["demand_distribution"]["rejected"]

      ServiceProfile.validate_bindings!(resolved)
    end
  end

  test "a polar night can serve a full-horizon rule and best effort uses effective seconds" do
    m = day(1) |> put_in(["requests", Access.at(0), "target", "latitude_deg"], 89)

    resolved =
      ServiceProfile.resolve!(m, 7100, [{"search-10", 1}],
        luminous_efficacy: 70,
        best_effort: true
      )

    [q] = resolved["requests"]
    service = q["parameters"]["site_service"]
    c = service["coverage"]
    assert service["target"]["value"] == 10 / 70
    assert c["rule"]["kind"] == "absolute"
    assert c["max_gap_s"] == :null
    assert c["max_shortfall_s"] == 86400
    assert c["handover_overlap_s"] == 2
    assert 7100 = Coverage.validate!(resolved)
    ServiceProfile.validate_bindings!(resolved)
  end

  test "a uniform profile accepts named sites and replays from a self-contained selection" do
    m =
      day(1)
      |> put_in(["requests", Access.at(0), "target", "id"], "south")
      |> put_in(["requests", Access.at(0), "target", "latitude_deg"], 0)

    assert_raise ArgumentError, ~r/site-N/, fn ->
      ServiceProfile.resolve!(m, 7100, [{"search-10", 1}, {"event-ambient", 1}])
    end

    resolved = ServiceProfile.resolve!(m, 7100, [{"event-ambient", 1}])
    [q] = resolved["requests"]
    assert q["target"]["id"] == "south"
    assert :ok = ServiceProfile.validate_bindings!(resolved)
    recorded = resolved["demand_distribution"]["service_profiles"]

    save = fn selection ->
      digest = Orbital.Artifact.Encoding.content_digest(Map.delete(selection, "sha256"))

      put_in(resolved, ~w(demand_distribution service_profiles), %{selection | "sha256" => digest})
    end

    revised =
      recorded |> put_in(~w(references paths), "Archived edition") |> Map.put("version", 2)

    assert :ok = ServiceProfile.validate_bindings!(save.(revised))

    for invalid <- [
          put_in(recorded, ~w(profiles event-ambient target value), 3),
          put_in(recorded, ~w(profiles event-ambient basis target), "missing"),
          put_in(recorded, ~w(overrides best_effort), "false"),
          put_in(recorded, ~w(efficacy lm_per_w), 70),
          put_in(recorded, ["mix", Access.at(0), "id"], "unknown")
        ] do
      assert_raise ArgumentError, fn -> ServiceProfile.validate_bindings!(save.(invalid)) end
    end
  end

  test "paired PV gates reach the illumination session and stale labels fail preparation" do
    m = day(1) |> put_in(["requests", Access.at(0), "target", "latitude_deg"], 0)
    resolved = ServiceProfile.resolve!(m, 7100, [{"pv-200-2h", 1}], luminous_efficacy: 70)
    [q] = resolved["requests"]
    assert q["parameters"]["site_service"]["target"]["value"] == 200
    assert length(q["parameters"]["site_service"]["coverage"]["windows"]) == 2
    {short, _} = ConstellationScaling.clustered_inputs!(6, 1)
    %{context: scene} = ReferenceMission.prepare!(short)

    {:ok, session, _} =
      Illumination.prepare(
        ReferenceMission.request!(q),
        hd(m["assets"])["payloads"]["illumination"],
        scene
      )

    assert session.max_sun_elevation == 0

    for {path, value} <- [
          {~w(maximum_target_sun_elevation_deg), -6},
          {~w(site_service target value), 0.1},
          {~w(site_service coverage profile_id), "search-10"},
          {~w(site_service coverage max_gap_s), 1}
        ] do
      edited = put_in(resolved, ["requests", Access.at(0), "parameters" | path], value)

      assert_raise ArgumentError, ~r/invalid illumination service profile/, fn ->
        ReferenceMission.prepare!(%{edited | "sample_step_s" => 30})
      end
    end

    assert_raise ArgumentError, fn ->
      ServiceProfile.validate_bindings!(
        put_in(resolved, ~w(demand_distribution service_profiles sha256), "wrong")
      )
    end
  end
end
