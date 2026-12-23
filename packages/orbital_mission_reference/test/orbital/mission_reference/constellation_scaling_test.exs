defmodule Orbital.MissionReference.ConstellationScalingTest do
  use ExUnit.Case, async: false
  alias Orbital.MissionReference.{ConstellationScaling, ReferenceMission}

  test "nested 100-spacecraft fixture preserves the six-asset baseline and fixed numerical controls" do
    {m, s} = ConstellationScaling.clustered_inputs!(6)
    original = ReferenceMission.load!("priv/studies/small_constellation.json")
    assert m === original
    {large, study} = ConstellationScaling.clustered_inputs!(100)
    assert length(large["assets"]) == 100 and length(large["requests"]) == 9
    assert Enum.take(large["assets"], 6) === m["assets"]
    assert large["requests"] === m["requests"]
    assert Enum.uniq_by(large["assets"], & &1["id"]) == large["assets"]

    assert Enum.all?(
             large["assets"],
             &(&1["initial_argument_of_latitude_deg"] >= 0 and
                 &1["initial_argument_of_latitude_deg"] < 360)
           )

    assert study["resolution_level"] === s["resolution_level"]
    assert study["refinement"] === s["refinement"]
    assert study["horizon"]["ends_at_s"] == s["horizon"]["ends_at_s"]
    assert map_size(study["resources"]["assets"]) == 100
    assert map_size(study["horizon"]["terminals"]) == 100
  end

  test "demand can grow explicitly and mode bindings remain complete" do
    {m, s} = ConstellationScaling.clustered_inputs!(100, 100)
    assert length(m["requests"]) == 100
    ids = Enum.map(m["requests"], & &1["id"])
    assert Enum.uniq(ids) == ids

    for {_, p} <- s["path_constraints"]["assets"],
        do: assert(Enum.sort(Map.keys(p["activity_modes"])) == Enum.sort(ids))
  end

  test "full target fixture reuses each template's complete request mode bindings" do
    {mission, study} = ConstellationScaling.fleet_inputs!("illumination", 6000, 2000)
    assert length(mission["assets"]) == 6000
    templates = study["path_constraints"]["assets"]
    assert map_size(templates["demo-6"]["activity_modes"]) == 2000
    assert :erts_debug.same(templates["demo-6"], templates["demo-6000"])
  end

  test "2,000 distinct sites are admitted only for disk-backed anchor preparation" do
    {mission, _study} = ConstellationScaling.fleet_inputs!("illumination", 6, 2000)
    assert length(Enum.uniq_by(mission["requests"], & &1["target"]["id"])) == 2000

    assert_raise ArgumentError, ~r/requests must contain 0..100 entries/, fn ->
      ReferenceMission.prepare!(mission)
    end

    Orbital.MissionReference.TrajectoryBlocks.with_store(fn directory ->
      assert length(ReferenceMission.prepare_anchors!(mission, directory).requests) == 2000
      excessive = Map.update!(mission, "requests", &[hd(&1) | &1])

      assert_raise ArgumentError, ~r/requests must contain 0..2000 entries/, fn ->
        ReferenceMission.prepare_anchors!(excessive, directory)
      end
    end)
  end

  test "the published prefixes preserve plane, phase, state, and shell proportions" do
    for design <- ["illumination", "mixed"] do
      {full, _} = ConstellationScaling.fleet_inputs!(design, 6000, 1)
      evidence = full["constellation"]
      {explicit, _} = ConstellationScaling.fleet_inputs!(evidence["resolved_design"], 6000, 1)
      assert explicit["assets"] === full["assets"]

      for key <- ~w(expansion_sha256 state_sha256 members classes) do
        assert explicit["constellation"][key] === evidence[key]
      end

      all = evidence["members"]
      target = Enum.frequencies_by(all, & &1["shell"])
      assert length(Enum.uniq_by(all, &{&1["shell"], &1["plane"], &1["slot"]})) == 6000

      for size <- [16, 64, 500, 2000] do
        {prefix, _} = ConstellationScaling.fleet_inputs!(design, size, 1)
        members = prefix["constellation"]["members"]
        assert members == Enum.take(all, size)
        assert prefix["assets"] == Enum.take(full["assets"], size)
        actual = Enum.frequencies_by(members, & &1["shell"])

        for {shell, count} <- target do
          assert abs(actual[shell] - size * count / 6000) <= 1
        end

        if design == "illumination" do
          # Preserve the populated terminator planes' larger share even in small subsets.
          plane_counts = Enum.frequencies_by(members, &{&1["shell"], &1["plane"]})

          for {{shell, plane}, n} <- Enum.frequencies_by(all, &{&1["shell"], &1["plane"]}) do
            assert abs(Map.get(plane_counts, {shell, plane}, 0) - size * n / 6000) <= 1
          end
        end

        if size == 16 do
          assert length(Enum.uniq_by(members, &{&1["shell"], &1["plane"]})) == size
          assert length(Enum.uniq_by(members, &floor(&1["nodal_phase_deg"] / 90))) == 4
        end
      end
    end
  end

  test "an authored design expands at the mission entry point and survives JSON round-trip" do
    {expanded, _study} = ConstellationScaling.fleet_inputs!("mixed", 6, 1)

    authored =
      expanded
      |> Map.put("constellation", expanded["constellation"]["design"])
      |> Map.update!("assets", &Enum.map(&1, fn asset -> Map.delete(asset, "initial_state") end))

    prepared =
      authored
      |> :json.encode()
      |> IO.iodata_to_binary()
      |> :json.decode()
      |> ReferenceMission.prepare!()

    assert prepared.metadata["configuration"] == expanded
    mislabeled = put_in(expanded, ["constellation", "members"], [])
    assert_raise ArgumentError, ~r/provenance/, fn -> ReferenceMission.prepare!(mislabeled) end

    [first | rest] = expanded["assets"]
    altered = put_in(first, ["initial_state", "position_km"], [7000, 0, 0])

    assert_raise ArgumentError, ~r/provenance/, fn ->
      ReferenceMission.prepare!(%{expanded | "assets" => [altered | rest]})
    end
  end

  test "local twilight demand windows preserve both sides of UTC midnight and the mode binding" do
    {m, s} = ConstellationScaling.fleet_day_inputs!("mixed", 1, 2000)
    {other, _} = ConstellationScaling.fleet_day_inputs!("illumination", 2, 2000)
    assert other["requests"] == m["requests"]
    wait = s["attitude"]["assets"]["demo-1"]["wait_policy"]
    park = wait["park_quaternion_wxyz"]
    assert park == s["attitude"]["assets"]["demo-1"]["initial"]["quaternion_wxyz"]
    assert park == s["horizon"]["terminals"]["demo-1"]["quaternion_wxyz"]
    assert m["demand_distribution"]["centre_sun_at_or_below_minus_6_deg"] == 1255
    groups = Enum.group_by(m["requests"], & &1["target"]["id"])
    assert map_size(groups) == 2000
    assert length(m["requests"]) == 2084

    for {_, segments} <- groups do
      assert Enum.sum(for r <- segments, do: r["ends_at_s"] - r["starts_at_s"]) == 3600

      for r <- segments do
        assert r["starts_at_s"] >= m["epoch_s"]
        assert r["ends_at_s"] <= m["epoch_s"] + 86400
        assert Map.has_key?(s["path_constraints"]["assets"]["demo-1"]["activity_modes"], r["id"])
      end
    end

    # The first site is at 180 W and has an evening window.
    [first] = groups["site-0"]
    assert first["starts_at_s"] - m["epoch_s"] == 6.5 * 3600
    assert first["ends_at_s"] - m["epoch_s"] == 7.5 * 3600
  end

  test "one-million subsystem budgets and fixture sizes remain bounded" do
    for {n, d} <- [{5, 9}, {101, 9}, {6, 0}, {100, 101}, {6.0, 9}],
        do: assert_raise(ArgumentError, fn -> ConstellationScaling.clustered_inputs!(n, d) end)

    constructors = [
      fn n ->
        Orbital.MissionAnalysis.Attitude.Policy.new!(%{},
          profile_step_s: 1,
          derivative_step_s: 0.1,
          search_step_s: 1,
          max_candidate_starts: 32,
          max_evaluations: n
        )
      end,
      fn n ->
        Orbital.MissionAnalysis.Path.Policy.new!(%{},
          sample_steps_s: [1],
          max_samples_per_segment: 100,
          max_evaluations: n
        )
      end,
      fn n ->
        Orbital.MissionAnalysis.Resource.Policy.new!(%{},
          sample_steps_s: [1],
          max_intervals_per_asset: 100,
          max_evaluations: n
        )
      end
    ]

    for make <- constructors do
      assert make.(1_000_000).max_evaluations == 1_000_000
      assert_raise ArgumentError, fn -> make.(1_000_001) end
    end
  end

  test "memory failure is explicit, saved and stops later cases" do
    dir = Path.join(System.tmp_dir!(), "scaling-cap-#{System.unique_integer([:positive])}")
    on_exit(fn -> File.rm_rf!(dir) end)

    assert_raise Mix.Error, fn ->
      Mix.Tasks.Orbital.Mission.Scaling.run([
        "--output-dir",
        dir,
        "--sizes",
        "6,25",
        "--memory-mb",
        "16"
      ])
    end

    report = ReferenceMission.load!(Path.join(dir, "summary.json"))
    assert report["unprocessed_sizes"] == [25]
    assert hd(report["runs"])["status"] == "memory_budget_exceeded"
    refute File.exists?(Path.join(dir, "summary-25.json"))
    refute ConstellationScaling.supported?(hd(report["runs"]))
  end

  test "timeout stops a large case without producing a supported summary" do
    result =
      ConstellationScaling.run_case!(100, 100,
        max_memory_bytes: 8_000_000_000,
        timeout_ms: 1000,
        profile: true
      )

    assert result["status"] == "timeout"
    refute Map.has_key?(result, "summary")
    refute ConstellationScaling.supported?(result)
    assert result["stack_profile"]["sample_count"] > 0
  end

  test "invalid CLI controls are rejected before creating artifacts" do
    for args <- [
          [],
          ["--output-dir", "tmp/unused", "--sizes", "101"],
          ["--output-dir", "tmp/unused", "--sizes", "6,6"],
          ["--output-dir", "tmp/unused", "--requests", "101"],
          ["--output-dir", "tmp/unused", "--memory-mb", "0"]
        ],
        do: assert_raise(Mix.Error, fn -> Mix.Tasks.Orbital.Mission.Scaling.run(args) end)
  end
end
