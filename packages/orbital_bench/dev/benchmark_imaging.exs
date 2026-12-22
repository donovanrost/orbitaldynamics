# Run from orbital_mission_reference. Supply the four platform library paths
# without extensions to compare the same controls in a fresh native VM.
alias Orbital.MissionAnalysis.{Budget, Support.ReplayCache}

alias Orbital.MissionReference.{
  Attitude.Reference,
  ImagingStudy,
  ReferenceResolution,
  TrajectoryBlocks
}

alias Orbital.MissionReference.ReferenceResolution.RefinedScreen

{opts, [], []} =
  OptionParser.parse(System.argv(),
    strict: [
      illumination_nif: :string,
      path_nif: :string,
      battery_nif: :string,
      prepare_nif: :string,
      assets: :integer,
      targets: :integer
    ]
  )

native = opts[:illumination_nif] != nil

if native do
  Orbital.Reflector.Models.Illumination.Native.load!(Path.expand(opts[:illumination_nif]))
  Orbital.Reflector.Path.Native.load!(Path.expand(Keyword.fetch!(opts, :path_nif)))

  Orbital.MissionAnalysis.Resource.NativeBattery.load!(
    Path.expand(Keyword.fetch!(opts, :battery_nif))
  )

  :ok = Orbital.Astro.Propagators.J2.Batch.load(Path.expand(Keyword.fetch!(opts, :prepare_nif)))
end

{m, s} = ImagingStudy.inputs!(Keyword.get(opts, :assets, 16), Keyword.get(opts, :targets, 256))
controls = Keyword.put(ImagingStudy.options(m), :prepare_backend, :native)
controls = if native, do: Keyword.put(controls, :path_kernel, :native), else: controls

{us, {{report, times}, stages}} =
  :timer.tc(fn ->
    Budget.with_stage_times(fn -> Reference.run_profiled!(m, s, controls) end)
  end)

att = report["attitude_planning"]
resources = att["resource_feasibility"]

recorders =
  for {_, asset} <- resources["assets"],
      %{"id" => "recorder"} = model <- asset["models"],
      do: List.last(model["levels"])["final_state"]

true = length(recorders) == length(m["assets"])

totals =
  Map.new(~w(generated_bit stored_bit lost_bit downlinked_bit), fn key ->
    {key, Enum.sum_by(recorders, &Map.fetch!(&1, key))}
  end)

bookings = length(report["activities"])
true = abs(totals["generated_bit"] - bookings * 125_829_120) < 1
true = totals["lost_bit"] == 0
digest = fn value -> ReplayCache.digest(value) |> Base.encode16(case: :lower) end

# Rebuild the identical horizon index outside the timed planner. Count
# candidates before the model's coarse predicate, without rerunning searches.
{horizon_pairs, daylight_exclusions} =
  TrajectoryBlocks.with_store(fn dir ->
    {:ok, p} =
      ReferenceResolution.prepare(
        m,
        s["resolution_level"],
        [tracking_lookback_s: 1, time_tolerance_s: 0.01, max_extra_evaluations: 512],
        true,
        false,
        true,
        dir,
        anchor_step_s: 30,
        coarse_scan_s: 30,
        prepare_backend: controls[:prepare_backend]
      )

    assets = Enum.map(p.assets, &Orbital.MissionAnalysis.Asset.Source.prepare!/1)

    select =
      RefinedScreen.request_selector(p.options[:window_refinement], assets, p.requests, p.context)

    # An upper bound on solar elevation at any longitude. Between samples
    # the nearest epoch is at most 15 s away in this whole-day study.
    alias Orbital.Astro.Environment.CachedEnvironment
    alias Orbital.Astro.SphericalScene
    alias Orbital.Foundation.Epoch
    dataset = p.context.environment_config
    t0 = m["epoch_s"]
    stop = t0 + m["duration_s"]
    {:ok, rate} = CachedEnvironment.sun_direction_rate_bound(dataset, {t0, stop})
    margin = SphericalScene.degrees(15 * (rate + CachedEnvironment.angular_speed_bound()))

    declinations =
      CachedEnvironment.with_epoch_cache(p.context, fn ->
        for t <- t0..stop//30 do
          {:ok, env} = CachedEnvironment.at(Epoch.new!(t, :utc), dataset)

          SphericalScene.fixed(env, List.to_tuple(env.sun_direction))
          |> elem(2)
          |> :math.asin()
          |> SphericalScene.degrees()
        end
      end)

    {low, high} = Enum.min_max(declinations)

    dark =
      for r <- p.requests,
          lat = r.subject.latitude_deg,
          90 - max(lat - high, low - lat) + margin <
            r.parameters["minimum_target_sun_elevation_deg"],
          into: MapSet.new(),
          do: r.id

    {Enum.sum_by(assets, &length(select.(&1))), dark}
  end)

summary = report["sparse_discovery"]
reasons = Enum.group_by(report["selection_decisions"], & &1["request_id"], & &1["reason"])

# One demand per target. Count each unserved target once, retaining all
# distinct reasons recorded for it across proposed routes.
unserved =
  for r <- m["requests"],
      outcomes = Map.get(reasons, r["id"], []),
      "selected" not in outcomes do
    case Enum.uniq(outcomes) -- ["outside_shared_demand_route"] do
      [] when outcomes == [] ->
        if MapSet.member?(daylight_exclusions, r["id"]),
          do: "insufficient_daylight",
          else: "no_opportunity"

      [] ->
        "outside_shared_demand_route"

      failures ->
        failures |> Enum.sort() |> Enum.join("+")
    end
  end

true = length(unserved) + bookings == length(m["requests"])

IO.puts(
  :json.encode(%{
    native: native,
    elapsed_ms: us / 1000,
    timings: times,
    stages: stages,
    bookings: bookings,
    unserved_targets: Enum.frequencies(unserved),
    recorder: totals,
    horizon_exclusions: length(m["assets"]) * length(m["requests"]) - horizon_pairs,
    coarse_exclusions: horizon_pairs - summary["evaluated_pairs"],
    evaluated_pairs: summary["evaluated_pairs"],
    opportunity_evaluations: summary["opportunity_evaluation_count"],
    attitude_evaluations: att["model_evaluation_count"],
    path_evaluations: att["path_constraints"]["rule_evaluation_count"],
    resource_evaluations: resources["model_evaluation_count"],
    planning: att["planning_status"],
    path: att["path_status"],
    resources: resources["status"],
    decisions: Enum.frequencies_by(report["selection_decisions"], & &1["reason"]),
    native_prepared_assets: report["evidence_replay"]["native_prepared_assets"],
    # Preserve the full digest. Also compare the report with just the count of
    # platform-prepared trajectories set to the other run’s value to isolate backend provenance.
    comparison_sha256:
      digest.(
        put_in(
          report,
          ["evidence_replay", "native_prepared_assets"],
          if(native, do: 0, else: length(m["assets"]))
        )
      ),
    report_sha256: digest.(report),
    schedule_sha256: digest.(report["activities"]),
    decisions_sha256: digest.(report["selection_decisions"])
  })
)
