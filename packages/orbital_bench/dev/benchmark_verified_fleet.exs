# From orbital_mission_reference: MIX_ENV=prod mix run ../orbital_bench/dev/benchmark_verified_fleet.exs
alias Orbital.MissionAnalysis.Admission
alias Orbital.MissionReference.{Attitude.Reference, ConstellationScaling}

{opts, [], []} =
  OptionParser.parse(System.argv(),
    strict: [
      assets: :integer,
      sites: :integer,
      workers: :integer,
      workload: :string,
      planner: :string,
      resources: :boolean,
      max_rounds: :integer,
      retained_mib: :integer,
      illumination_nif: :string,
      discovery_node: :keep,
      limb_intervals: :boolean,
      beam_intervals: :boolean,
      idle_battery_bounds: :boolean
    ]
  )

size = Keyword.get(opts, :assets, 6)
sites = Keyword.get(opts, :sites, 2000)
workers = Keyword.get(opts, :workers, 4)
profile = Keyword.get(opts, :workload, "day-service")
planner = Keyword.get(opts, :planner, "bounded")

{mission, study} =
  case profile do
    "inherited" -> ConstellationScaling.day_inputs!(size, sites)
    "day-service" -> ConstellationScaling.day_service_inputs!(size, sites)
  end

study =
  study
  |> put_in(["path_constraints", "max_cached_results"], 65536)
  |> put_in(["path_constraints", "max_evaluations"], 100_000_000)

study = if Keyword.get(opts, :resources, true), do: study, else: Map.delete(study, "resources")
nif = Keyword.fetch!(opts, :illumination_nif) |> Path.expand()
Orbital.Reflector.Models.Illumination.Native.load!(nif)
nodes = Keyword.get_values(opts, :discovery_node) |> Enum.map(&String.to_atom/1)

for target <- nodes do
  true = Node.connect(target)
  true = :erpc.call(target, Orbital.Reflector.Models.Illumination.Native, :available, [])
end

specs =
  Map.new(
    mission["requests"],
    &{&1["target"]["id"], %{"priority" => &1["value"], "demand_s" => 40}}
  )

shared = %{sites: specs, site_change_s: 2, workers: workers}

shared =
  case planner do
    "bounded" ->
      Map.merge(shared, %{mode: :bounded, max_rounds: Keyword.get(opts, :max_rounds, 8)})

    "global" ->
      shared

    "greedy" ->
      nil
  end

budget = %Admission{
  workers: workers,
  spacecraft_work: 3_000_000,
  batch_work: 3_000_000,
  result_bytes: 32 * 1024 * 1024,
  retained_bytes: Keyword.get(opts, :retained_mib, 192) * 1024 * 1024,
  spool_bytes: 536_870_912,
  replay_evaluations: 2_000_000_000,
  output_bytes: 4_294_967_296
}

controls = [
  include_samples: false,
  refined_screen: true,
  discovery_sink: :summary,
  verification_sink: :compact_replay,
  admission: budget,
  anchor_step_s: 30,
  coarse_scan_s: 30,
  time_blocks: true,
  certified_interiors: true,
  limb_intervals: Keyword.get(opts, :limb_intervals, true),
  beam_intervals: Keyword.get(opts, :beam_intervals, true),
  idle_battery_bounds: Keyword.get(opts, :idle_battery_bounds, true),
  shared_demand: shared,
  discovery_nodes: if(nodes == [], do: [node()], else: nodes)
]

{us, {report, times}} = :timer.tc(fn -> Reference.run_profiled!(mission, study, controls) end)
by_request = Map.new(mission["requests"], &{&1["id"], &1["target"]["id"]})

verified =
  if planner == "bounded" do
    report["activities"]
  else
    att = report["attitude_planning"]

    Enum.filter(report["activities"], fn a ->
      id = a["asset_id"]
      resource = att["resource_feasibility"]

      get_in(att, ["horizon_coverage", "assets", id, "status"]) == "supported" and
        (resource == :null or get_in(resource, ["assets", id, "status"]) == "supported")
    end)
  end

bookings =
  Enum.map(
    verified,
    &%{
      "id" => &1["opportunity_id"],
      "site" => by_request[&1["request_id"]],
      "start_s" => &1["starts_at_s"],
      "end_s" => &1["ends_at_s"]
    }
  )

demand = Orbital.MissionAnalysis.Scheduling.SharedDemand.summary(bookings, specs)

result = %{
  workload: profile,
  planner: planner,
  spacecraft: size,
  sites: sites,
  workers: workers,
  resources: Keyword.get(opts, :resources, true),
  elapsed_ms: us / 1000,
  timings: times,
  bookings: length(bookings),
  score: demand["weighted_score"],
  credited_s: Enum.sum(Map.values(demand["credited_s"])),
  unmet_s: Enum.sum(Map.values(demand["unmet_s"])),
  schedule_sha256:
    Base.encode16(:crypto.hash(:sha256, :erlang.term_to_binary(bookings, [:deterministic])),
      case: :lower
    ),
  assets: report["assets"] || [],
  node_count: length(Enum.uniq([node() | nodes]))
}

IO.puts(:json.encode(result))
