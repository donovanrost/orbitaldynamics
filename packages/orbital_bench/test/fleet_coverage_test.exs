Code.require_file("../dev/fleet_coverage.exs", __DIR__)

defmodule Orbital.Bench.FleetCoverageTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionReference.ConstellationScaling

  test "the drivers reject ambiguous demand options" do
    for key <-
          ~w(profile_mix demand_seconds site_target reduced_demand coverage_target coverage_interval handover_overlap_s max_gap_s max_shortfall_s availability)a do
      assert_raise ArgumentError, fn ->
        FleetCoverage.options!([{:profile, "search-10"}, {key, 1}])
      end
    end

    for invalid <- [
          [best_effort: true],
          [luminous_efficacy: 90],
          [profile: "search-10", best_effort: true, coverage_screen: true],
          [profile_mix: "search-10:0"],
          [profile_mix: "search-10:1,"]
        ] do
      assert_raise ArgumentError, fn -> FleetCoverage.options!(invalid) end
    end
  end

  test "compact and publication summaries retain the mix without a spurious scalar target" do
    {m, s} = ConstellationScaling.fleet_day_inputs!("illumination", 1, 6, 1, "all-day")

    opts =
      FleetCoverage.options!(
        profile_mix: "search-10:2,event-ambient:1",
        luminous_efficacy: 80,
        coverage_screen: true
      )

    {m, s, shared} = FleetCoverage.prepare(m, s, opts, 1)
    assert shared.coverage_screen
    assert s["opportunity_search"]["entry_margin_s"] == 0
    assert m["demand_distribution"]["service_profiles"]["efficacy"]["lm_per_w"] == 80
    assert FleetCoverage.publication_target(opts, m) == %{}
    assert FleetCoverage.resolutions(m)["site-2"]["profile_id"] == "event-ambient"
    assert FleetCoverage.resolutions(m)["site-1"]["profile_id"] == "search-10"
    assert hd(m["requests"])["parameters"]["site_service"]["target"]["value"] == 10 / 80
  end
end
