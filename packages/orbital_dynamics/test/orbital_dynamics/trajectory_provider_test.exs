defmodule OrbitalDynamics.TrajectoryProviderTest do
  use ExUnit.Case, async: false
  alias Orbital.Astro.Trajectory.Provider
  alias Orbital.MissionAnalysis.Admission

  alias Orbital.MissionReference.{
    Attitude.Reference,
    ConstellationScaling,
    ReferenceMission,
    PlanRevision.Snapshot
  }

  alias Orbital.MissionVerification.PlanValidation.Checker
  alias Orbital.Foundation.Epoch

  @tle File.read!(Path.expand("../fixtures/trajectory/synthetic.tle", __DIR__))
  @oem File.read!(Path.expand("../fixtures/trajectory/synthetic.oem", __DIR__))
  @gp %{"kind" => "sgp4", "format" => "tle", "source" => @tle}
  @ephemeris %{"kind" => "ephemeris", "source" => @oem}
  @drag %{
    "kind" => "numerical",
    "gravity" => "j2",
    "drag" => %{"area_m2" => 2, "coefficient" => 2.2}
  }
  @orbit ~w(altitude_km initial_argument_of_latitude_deg local_time_ascending_node_h)
  @spk Path.expand("../../../orbital_astro/test/fixtures/ephemeris/de440s-excerpt.bsp", __DIR__)

  defp external(a, source), do: a |> Map.drop(@orbit) |> Map.put("propagator", source)

  defp load(name),
    do:
      ReferenceMission.load!(
        Application.app_dir(:orbital_mission_reference, "priv/studies/" <> name <> ".json")
      )

  defp fleet do
    {m, s} = ConstellationScaling.clustered_inputs!(6, 2)
    [a, b, c | rest] = m["assets"]

    m = %{
      m
      | "assets" => [
          external(a, @gp),
          external(b, @ephemeris),
          Map.put(c, "propagator", @drag) | rest
        ]
    }

    budget = %Admission{
      workers: 2,
      batch_work: 100_000,
      mission_work: 2_000_000,
      result_bytes: 16_000_000,
      retained_bytes: 32_000_000,
      spool_bytes: 32_000_000,
      opportunity_spool_bytes: 32_000_000,
      output_bytes: 32_000_000,
      replay_evaluations: 2_000_000
    }

    sites =
      Map.new(
        m["requests"],
        &{&1["target"]["id"],
         %{"priority" => 1, "service" => %{"kind" => "time_at_target", "seconds" => 20}}}
      )

    opts = [
      include_samples: false,
      refined_screen: true,
      discovery_sink: :summary,
      admission: budget,
      anchor_step_s: 30,
      coarse_scan_s: 30,
      verification_sink: :compact_replay,
      shared_demand: %{sites: sites, site_change_s: 2, workers: 2}
    ]

    {m, s, opts}
  end

  test "mixed discovery and verified scheduling reproduce each selected source and reject altered evidence" do
    {m, s, opts} = fleet()
    report = Reference.run!(m, s, opts)
    assert report["attitude_planning"]["planning_status"] == "supported"
    assert [%{"asset_id" => "demo-1"} | _] = report["activities"]
    sources = report["trajectory_providers"]
    assert map_size(sources) == 3
    assert sources["demo-1"]["kind"] == "sgp4"

    assert sources["demo-2"]["parameters"]["source_sha256"] ==
             Orbital.Artifact.Encoding.sha256_hex(@oem)

    assert sources["demo-2"]["max_position_residual_m"] < 1.0e-6

    for {_, e} <- sources do
      assert e["max_velocity_residual_m_s"] < 0.1
      assert e["max_position_residual_m"] < 1
    end

    provenance = report["evidence_replay"]
    rows = Enum.filter(report["opportunities"], &Map.has_key?(sources, &1["asset_id"]))
    assert length(rows) == 6
    windows = Reference.window_evidence!(m, s, opts, provenance, rows)

    for row <- rows,
        do:
          assert(
            Orbital.Artifact.Encoding.content_digest(windows[row["id"]]) == row["evidence_sha256"]
          )

    for key <- ~w(rows_sha256 kind) do
      changed = put_in(provenance, ["trajectory_providers", "demo-1", key], "changed")

      assert_raise ArgumentError, ~r/trajectory provider or row digest mismatch/, fn ->
        Reference.window_evidence!(m, s, opts, changed, [hd(rows)])
      end
    end

    forged =
      put_in(
        provenance,
        ["trajectory_providers", "demo-1", "rows_sha256"],
        String.duplicate("0", 64)
      )

    digest =
      Orbital.Artifact.Encoding.content_digest(
        Map.take(forged, ~w(mission_sha256 study_sha256 trajectory_providers))
      )

    forged = Map.put(forged, "trajectory_identity_sha256", digest)

    assert_raise ArgumentError, ~r/trajectory provider or row digest mismatch/, fn ->
      Reference.window_evidence!(m, s, opts, forged, rows)
    end

    altered = put_in(m, ["assets", Access.at(1), "propagator", "source"], @oem <> "\n")

    assert_raise ArgumentError, ~r/mission_sha256/, fn ->
      Reference.window_evidence!(altered, s, opts, provenance, rows)
    end
  end

  if System.get_env("ORBITAL_TEST_PLATFORM_NIF") &&
       System.get_env("ORBITAL_TEST_ILLUMINATION_NIF") do
    test "native mixed discovery matches scalar windows and decisions" do
      Orbital.MissionAnalysis.Native.load!(System.fetch_env!("ORBITAL_TEST_PLATFORM_NIF"))

      Orbital.Reflector.Models.Illumination.Native.load!(
        System.fetch_env!("ORBITAL_TEST_ILLUMINATION_NIF")
      )

      {m, s, opts} = fleet()
      scalar = Reference.run!(m, s, Keyword.put(opts, :search_backend, :reference))
      native = Reference.run!(m, s, opts)
      assert native["sparse_discovery"]["native_batch_results"] == 12

      for k <- ~w(activities opportunities trajectory_providers),
          do: assert(native[k] == scalar[k])
    end
  end

  test "mixed and element-initialized assets retain the applicable model limits" do
    {m, _, _} = fleet()
    limits = ReferenceMission.prepare!(Map.put(m, "sample_step_s", 30)).metadata["limits"]
    assert Enum.any?(limits, &String.contains?(&1, "J2-only"))
    assert Enum.any?(limits, &String.contains?(&1, "SGP4 residuals"))
    m = load("reference_horizon")
    asset = Map.put(hd(m["assets"]), "propagator", @drag)
    limits = ReferenceMission.prepare!(%{m | "assets" => [asset]}).metadata["limits"]
    assert Enum.any?(limits, &String.contains?(&1, "first-order mean J2"))
    refute Enum.any?(limits, &String.contains?(&1, "J2-only"))
  end

  test "an OEM asset can win a verified booking" do
    m = load("reference_horizon")
    {_, report} = verified(%{m | "assets" => [external(hd(m["assets"]), @ephemeris)]})
    assert report["activities"] != []
  end

  test "a drag trajectory produces a checked VLEO booking and binds source and table to a snapshot" do
    mission = load("reference_horizon")
    asset = hd(mission["assets"]) |> Map.merge(%{"altitude_km" => 250, "propagator" => @drag})

    mission =
      %{mission | "assets" => [asset]}
      |> update_in(["requests"], fn qs ->
        Enum.map(qs, &put_in(&1, ~w(target longitude_deg), -84))
      end)

    {inputs, r} = verified(mission)
    assert r["activities"] != []

    for key <- ~w(kind rows_sha256 recipe_sha256) do
      changed = put_in(r, ["trajectory_providers", "demo-1", key], String.duplicate("1", 64))
      check = Checker.snapshot(Snapshot.new!(inputs, changed))
      assert Enum.any?(check["issues"], &(&1["code"] == "trajectory_provider"))
    end

    # Forge a self-consistent replacement grid, including the aggregate digest.
    altered =
      Map.merge(r["trajectory_providers"]["demo-1"], %{
        "anchor_step_s" => 25,
        "anchor_count" => 11
      })

    providers = %{"demo-1" => altered}

    digest =
      Orbital.Artifact.Encoding.content_digest(%{
        "mission_sha256" => Orbital.Artifact.Encoding.content_digest(mission),
        "study_sha256" => Orbital.Artifact.Encoding.content_digest(inputs["study"]),
        "trajectory_providers" => providers
      })

    changed =
      r
      |> Map.put("trajectory_providers", providers)
      |> Map.put("trajectory_identity_sha256", digest)
      |> update_in(["analyses"], fn rows ->
        Enum.map(rows, &put_in(&1, ~w(trajectory_assumptions trajectory_provider), altered))
      end)

    check = Checker.snapshot(Snapshot.new!(inputs, changed))
    assert Enum.any?(check["issues"], &(&1["code"] == "trajectory_provider"))

    assert {:error, :unsupported_horizon_provider} =
             Reference.run_profiled(mission, Map.put(inputs["study"], "rolling_horizon", %{}))
  end

  defp verified(m) do
    s = load("illumination_horizon")
    inputs = %{"mission" => m, "study" => s, "service_unavailable_asset_ids" => []}
    r = Reference.run!(m, s, anchor_step_s: 30)
    assert r["attitude_planning"]["planning_status"] == "supported"
    assert Checker.snapshot(Snapshot.new!(inputs, r))["issues"] == []
    {inputs, r}
  end

  test "a lunar numerical source is verified on the shared Earth grid" do
    m = load("reference_horizon")

    recipe = %{
      "kind" => "numerical",
      "origin" => "moon",
      "gravity" => "point_mass",
      "third_body" => %{"spk_base64" => Base.encode64(File.read!(@spk))}
    }

    cart = %{"position_km" => [1900, 0, 0], "velocity_km_s" => [0, 0.1, 1.6]}
    asset = hd(m["assets"]) |> external(recipe) |> Map.put("initial_state", cart)
    {_, report} = verified(%{m | "assets" => [asset]})
    evidence = report["trajectory_providers"][asset["id"]]
    assert evidence["origin"] == "earth"
    assert evidence["parameters"]["source_frame"] == "moon_eme2000"
  end

  test "GEO visibility is clipped to the horizon with zonal or Sun and Moon dynamics" do
    m = load("reference_horizon")
    angle = 21 * :math.pi() / 180
    r = 42164
    v = :math.sqrt(398_600.4418 / r)

    cart = %{
      "position_km" => [r * :math.cos(angle), r * :math.sin(angle), 0],
      "velocity_km_s" => [-v * :math.sin(angle), v * :math.cos(angle), 0]
    }

    a = hd(m["assets"]) |> Map.drop(@orbit) |> Map.put("initial_state", cart)

    geo = %{
      "kind" => "numerical",
      "gravity" => "j2",
      "third_body" => %{"spk_base64" => Base.encode64(File.read!(@spk))}
    }

    for asset <- [a, Map.put(a, "propagator", geo)] do
      mission =
        %{m | "assets" => [asset]}
        |> update_in(["requests"], fn qs ->
          Enum.map(qs, &put_in(&1, ~w(parameters site_service target value), 1.0e-9))
        end)

      {_, report} = verified(mission)
      assert length(report["activities"]) == 2
      assert length(report["opportunities"]) == 2

      for window <- report["opportunities"] do
        assert window["starts_at_s"] == m["epoch_s"] + 1
        assert window["ends_at_s"] == m["epoch_s"] + m["duration_s"]
      end
    end
  end

  test "TLE and OMM reproduce scalar SGP4 in the scheduling frame" do
    alias Orbital.Astro.Environment.SourceBoundProvider
    alias Orbital.Foundation.{Frame, Vector3}
    alias Orbital.Astro.Trajectory.Hermite
    p = ReferenceMission.prepare!(load("reference_horizon"))

    ctx = %{
      epoch: Epoch.new!(820_497_600, :utc),
      duration: 250,
      step: 30,
      environment: p.context.environment_config
    }

    omm = File.read!(Path.expand("../fixtures/trajectory/synthetic.omm", __DIR__))
    tle = Provider.prepare!(@gp, ctx)
    assert Provider.prepare!(%{@gp | "source" => omm, "format" => "omm"}, ctx).rows == tle.rows
    {:ok, record} = Orbital.OrbitData.Tle.decode(@tle)
    {:ok, model} = Orbital.Sgp4.init(record.elements)
    {:ok, policy} = SourceBoundProvider.timeline(ctx.environment)

    for t <- [0, 12.25, 30, 169.5, 249.5] do
      epoch = Epoch.add(ctx.epoch, t)

      {:ok, direct} =
        Orbital.Sgp4.state_at(model, epoch, frame: Frame.earth_inertial_j2000(), policy: policy)

      [a, b] = Enum.slice(Provider.states(tle), floor(t / 30), 2)

      sample =
        Hermite.sample(a, b, Epoch.diff(epoch, a.epoch), Epoch.diff(b.epoch, a.epoch), epoch)

      assert Vector3.norm(Vector3.subtract(sample.position_km, direct.position_km)) < 0.001
      assert Vector3.norm(Vector3.subtract(sample.velocity_km_s, direct.velocity_km_s)) < 0.0001
    end
  end

  test "aligned OEM subdivisions recover source knots and reject gaps and conflicting metadata" do
    ctx = %{epoch: Epoch.new!(820_497_600, :utc), step: 15, duration: 250}
    source = Provider.prepare!(@ephemeris, ctx)
    states = Provider.states(source)
    e = source.assumptions["trajectory_provider"]
    assert e["max_position_residual_m"] < 1.0e-6
    {:ok, %{segments: [seg]}} = Orbital.Ccsds.Oem.decode(@oem)

    for {state, {_, x, y, z, u, v, w}} <- Enum.zip(Enum.take_every(states, 2), seg.samples) do
      assert state.position_km == {x, y, z}
      assert state.velocity_km_s == {u, v, w}
    end

    [_, segment] = String.split(@oem, "META_START")

    for {text, reason} <- [
          {@oem <> "META_START" <> String.replace(segment, "T00:", "T01:"), :oem_segment_count},
          {String.replace(@oem, "EME2000", "GCRF"), :unsupported_oem_frame},
          {String.replace(@oem, "UTC", "TAI") |> String.replace("Z ", " "),
           :unsupported_time_scale},
          {String.replace(@oem, "EARTH", "MOON"), :unsupported_origin},
          {String.replace(@oem, "HERMITE", "LAGRANGE"), :unsupported_oem_interpolation},
          {String.replace(@oem, ~r/2026-01-01T00:01:00\.000000Z[^\n]*/, ""), :oem_gap},
          {String.replace(
             @oem,
             "META_STOP",
             "USEABLE_START_TIME = 2026-01-01T00:00:10\nMETA_STOP"
           ), :oem_coverage}
        ] do
      assert refusal(%{@ephemeris | "source" => text}, ctx) == reason
    end

    for step <- [20, 60], do: assert(refusal(@ephemeris, %{ctx | step: step}) == :oem_grid)
    assert refusal(@ephemeris, %{ctx | duration: 301}) == :oem_coverage
  end

  test "invalid declarations fail before evaluating a source" do
    ctx = %{epoch: Epoch.new!(820_497_600, :utc), step: 1, duration: 250}

    for {key, value, reason} <- [
          {"origin", "moon", :missing_translation_spk},
          {"time_scale", "tdb", :unsupported_time_scale},
          {"maneuvers", [%{}], :unsupported_maneuvers},
          {"position_tolerance_m", 0, {:invalid_tolerance, "position_tolerance_m"}}
        ] do
      assert refusal(Map.put(@drag, key, value), ctx) == reason
    end

    assert refusal(@drag, %{ctx | duration: 86400}) == :check_grid_too_large
    {:ok, t} = Orbital.Ccsds.Epoch.to_epoch("2016-12-31T23:59:30", "UTC")
    assert refusal(@drag, %{ctx | epoch: t}) == :utc_span_crosses_leap_second
    assert {:unknown_or_ambiguous_provider, _} = refusal(%{"kind" => "missing"}, ctx)
  end

  defp refusal(spec, ctx),
    do: assert_raise(Provider.Error, fn -> Provider.prepare!(spec, ctx) end).reason
end
