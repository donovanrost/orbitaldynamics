# Run from orbital_mission_reference. Each line is one independently timed idle spacecraft.
alias Orbital.Foundation.{CentralBody, Vector3}
alias Orbital.MissionAnalysis.{Admission, Budget}
alias Orbital.MissionReference.{Attitude.Reference, ConstellationScaling, ReferenceMission}

{opts, [], []} =
  OptionParser.parse(System.argv(),
    strict: [
      design: :string,
      assets: :integer,
      admission: :string,
      platform_nif: :string,
      illumination_nif: :string,
      idle_horizon_bounds: :boolean,
      member: :keep
    ]
  )

design = Keyword.fetch!(opts, :design)
size = Keyword.get(opts, :assets, 64)
members = Keyword.get_values(opts, :member)
admission = Keyword.fetch!(opts, :admission) |> ReferenceMission.load!() |> Admission.from_map!()
enabled = Keyword.get(opts, :idle_horizon_bounds, true)

if path = opts[:illumination_nif], do: Orbital.Reflector.Models.Illumination.Native.load!(path)

kernel =
  if path = opts[:platform_nif] do
    Orbital.MissionAnalysis.Native.load!(Path.expand(path))
    :native
  end

{mission, study} = ConstellationScaling.fleet_day_inputs!(design, size, 1)
sun = List.to_tuple(mission["constellation"]["sun_direction"])
earth = CentralBody.earth()
pairs = Enum.zip(mission["assets"], mission["constellation"]["members"])
unless members -- Enum.map(mission["assets"], & &1["id"]) == [], do: raise("unknown member")

for {asset, member} <- pairs, id = asset["id"], members == [] or id in members do
  input =
    mission
    |> Map.drop(["constellation", "demand_distribution"])
    |> Map.merge(%{"assets" => [asset], "requests" => []})

  selected =
    Enum.reduce(~w(attitude resources path_constraints horizon), study, fn section, acc ->
      field = if section == "horizon", do: "terminals", else: "assets"
      update_in(acc, [section, field], &Map.take(&1, [id]))
    end)
    |> put_in(["path_constraints", "assets", id, "activity_modes"], %{})
    |> put_in(["path_constraints", "reuse_sun_checks"], true)
    |> put_in(["path_constraints", "max_cached_results"], 65_536)
    |> put_in(["path_constraints", "max_evaluations"], 2_000_000_000)

  {{report, _}, times} =
    Budget.with_stage_times(fn ->
      Reference.run_profiled!(input, selected,
        admission: admission,
        verification_sink: :compact_replay,
        discovery_sink: :summary,
        refined_screen: true,
        site_index: true,
        include_samples: false,
        anchor_step_s: 30,
        path_kernel: kernel,
        moving_limb: kernel != nil,
        interval_checks: ["reflected_beam"],
        limb_intervals: true,
        idle_battery_bounds: true,
        idle_horizon_bounds: enabled
      )
    end)

  # Epoch circular-orbit, cylindrical-shadow proxy for selecting challenging geometries.
  r = List.to_tuple(asset["initial_state"]["position_km"])
  h = Vector3.cross(r, List.to_tuple(asset["initial_state"]["velocity_km_s"]))
  beta = :math.asin(min(1.0, abs(Vector3.dot(h, sun)) / (Vector3.norm(h) * Vector3.norm(sun))))
  radius = Vector3.norm(r)

  arc =
    :math.acos(
      min(
        1.0,
        :math.sqrt(1 - :math.pow(earth.equatorial_radius_km / radius, 2)) / :math.cos(beta)
      )
    )

  eclipse = 2 * arc * :math.sqrt(:math.pow(radius, 3) / earth.mu_km3_s2)
  attitude = report["attitude_planning"]
  horizon = attitude["horizon_coverage"]["assets"][id]
  evidence = horizon["terminal_path_evidence"]

  IO.puts(
    :json.encode(%{
      design: design,
      asset: id,
      shell: member["shell"],
      absolute_beta_deg: beta * 180 / :math.pi(),
      circular_eclipse_s: eclipse,
      idle_horizon_bounds: enabled,
      horizon: horizon["status"],
      resource: attitude["resource_feasibility"]["assets"][id]["status"],
      certificate: evidence["idle_horizon_certificate"] || :null,
      levels: evidence["levels"] || [],
      stages: times
    })
  )
end
