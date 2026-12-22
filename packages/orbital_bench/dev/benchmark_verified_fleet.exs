Code.require_file("fleet_coverage.exs", __DIR__)
# From orbital_mission_reference: MIX_ENV=prod mix run ../orbital_bench/dev/benchmark_verified_fleet.exs
alias Orbital.Astro.Propagators.J2.Batch
alias Orbital.MissionAnalysis.Admission
alias Orbital.MissionReference.{Attitude.Reference, ConstellationScaling}

{opts, []} =
  OptionParser.parse!(System.argv(),
    strict: [
      synthetic_heights: :boolean,
      discovery_only: :boolean,
      publication_probe: :boolean,
      preparation_only: :boolean,
      prepare_nif: :string,
      prepare_backend: :string,
      search_backend: :string,
      probe_seconds: :integer,
      profile_first_plan: :string,
      assets: :integer,
      sites: :integer,
      workers: :integer,
      prefetch_batches: :integer,
      design: :string,
      availability: :string,
      profile: :string,
      profile_mix: :string,
      luminous_efficacy: :float,
      best_effort: :boolean,
      coverage_target: :float,
      coverage_interval: :string,
      shell_radius_km: :float,
      max_gap_s: :integer,
      max_shortfall_s: :integer,
      handover_overlap_s: :integer,
      coverage_screen: :boolean,
      planner: :string,
      resources: :boolean,
      force_recompute: :boolean,
      route_screens: :boolean,
      audit_screens: :boolean,
      tokens: :integer,
      max_rounds: :integer,
      max_trials: :integer,
      max_repairs: :integer,
      retained_mib: :integer,
      illumination_nif: :string,
      platform_nif: :string,
      path_kernel: :string,
      moving_limb: :boolean,
      discovery_node: :keep,
      loopback: :boolean,
      limb_intervals: :boolean,
      beam_intervals: :boolean,
      standby_bounds: :boolean,
      idle_horizon_bounds: :boolean,
      idle_battery_bounds: :boolean
    ]
  )

opts = FleetCoverage.options!(opts)

if path = opts[:platform_nif], do: Orbital.MissionAnalysis.Native.load!(path)

backend =
  case Keyword.get(opts, :search_backend, "native") do
    "native" -> :native
    "reference" -> :reference
    _ -> raise ArgumentError, "search backend must be native or reference"
  end

size = Keyword.get(opts, :assets, 6)
sites = Keyword.get(opts, :sites, 2000)
workers = Keyword.get(opts, :workers, 4)
design = Keyword.get(opts, :design, "illumination")
planner = if opts[:discovery_only], do: "global", else: Keyword.get(opts, :planner, "global")
availability =
  if FleetCoverage.continuous?(opts), do: "all-day", else: Keyword.get(opts, :availability, "twilight")
if path = opts[:prepare_nif], do: :ok = Batch.load(path)

preparation =
  case opts[:prepare_backend] do
    nil ->
      if Batch.available?(), do: :native, else: :reference

    "native" ->
      unless Batch.available?(),
        do: raise(ArgumentError, "native preparation requires --prepare-nif")

      :native

    "reference" ->
      :reference

    _ ->
      raise ArgumentError, "prepare backend must be native or reference"
  end

{setup_us, {mission, study}} =
  :timer.tc(fn ->
    ConstellationScaling.fleet_day_inputs!(design, size, sites, 1, availability)
  end)

synthetic? = Keyword.get(opts, :synthetic_heights, false)

mission =
  if synthetic? do
    # A golden-ratio sequence cubed to favour low terrain, in ellipsoidal km.
    Map.update!(mission, "requests", fn requests ->
      Enum.map(requests, fn request ->
        # Both parts of a window split at midnight refer to the same site.
        "site-" <> index = request["target"]["id"]
        x = String.to_integer(index) * 0.6180339887498949
        u = x - floor(x)
        put_in(request, ["target", "altitude_km"], 9.5 * u * u * u - 0.5)
      end)
    end)
  else
    mission
  end

specs =
  Map.new(
    mission["requests"],
    &{&1["target"]["id"], %{"priority" => &1["value"], "service" => %{"kind"=>"time_at_target","seconds"=>40}}}
  )

shared = %{sites: specs, site_change_s: 2, workers: workers}

{mission, study, shared} =
  if FleetCoverage.continuous?(opts) do
    unless planner == "global", do: raise(ArgumentError, "coverage requires global scheduling")
    FleetCoverage.prepare(mission, study, opts, workers)
  else
    {mission, study, shared}
  end

if opts[:preparation_only] do
  alias Orbital.MissionReference.{ReferenceMission, TrajectoryBlocks}
  config = %{mission | "sample_step_s" => 30, "max_step_s" => 1}
  budget = %{spool_bytes: 536_870_912}

  TrajectoryBlocks.with_store(fn directory ->
    {us, result} =
      :timer.tc(fn ->
        ReferenceMission.prepare_anchors!(
          config,
          directory,
          :bounded,
          workers,
          budget,
          preparation
        )
      end)

    IO.puts(
      :json.encode(%{
        design: design,
        spacecraft: length(result.assets),
        workers: workers,
        backend: preparation,
        demand_distribution: mission["demand_distribution"],
        setup_ms: setup_us / 1000,
        preparation_ms: us / 1000,
        spool_bytes: result.spool_bytes
      })
    )
  end)

  System.halt(0)
end

mission =
  if tokens = opts[:tokens] do
    true = is_integer(tokens) and tokens > 0

    Map.update!(mission, "assets", fn assets ->
      Enum.map(assets, &put_in(&1, ["resource_budgets", "observation_tokens"], tokens))
    end)
  else
    mission
  end

study =
  study
  |> put_in(["path_constraints", "max_cached_results"], 65536)
  |> put_in(["path_constraints", "max_evaluations"], 2_000_000_000)
  |> put_in(["resources", "max_evaluations"], 2_000_000_000)
  |> put_in(["attitude", "max_evaluations"], 2_000_000_000)

study = if Keyword.get(opts, :resources, true), do: study, else: Map.delete(study, "resources")
nif = Keyword.fetch!(opts, :illumination_nif) |> Path.expand()
Orbital.Reflector.Models.Illumination.Native.load!(nif)

kernel =
  case opts[:path_kernel] do
    nil ->
      nil

    "reference" ->
      :reference

    "native" ->
      unless opts[:platform_nif], do: raise(ArgumentError, "native path requires --platform-nif")
      :native
  end

nodes = Keyword.get_values(opts, :discovery_node) |> Enum.map(&String.to_atom/1)

{peer, nodes} =
  if opts[:loopback] do
    if not Node.alive?(), do: Node.start(:"fleet_benchmark@127.0.0.1", :longnames)

    {:ok, peer, target} =
      :peer.start_link(%{
        name: :fleet_benchmark_worker,
        host: ~c"127.0.0.1",
        longnames: true,
        connection: :standard_io,
        args: [~c"+S", ~c"2:2", ~c"-setcookie", Atom.to_charlist(Node.get_cookie())]
      })

    :ok = :erpc.call(target, :code, :add_paths, [:code.get_path()])
    {:ok, _} = :erpc.call(target, Application, :ensure_all_started, [:orbital_mission_reference])
    :ok = :erpc.call(target, Orbital.Reflector.Models.Illumination.Native, :load!, [nif])
    if path = opts[:prepare_nif], do: :ok = :erpc.call(target, Batch, :load, [Path.expand(path)])
    {peer, [node(), target]}
  else
    {nil, nodes}
  end

for target <- nodes, target != node() do
  true = Node.connect(target)
  true = :erpc.call(target, Orbital.Reflector.Models.Illumination.Native, :available, [])
end

shared =
  case planner do
    "bounded" ->
      Map.merge(shared, %{
        mode: :bounded,
        route_screens: Keyword.get(opts, :route_screens, true),
        audit_screens: Keyword.get(opts, :audit_screens, false),
        force_recompute: Keyword.get(opts, :force_recompute, false),
        max_trials: opts[:max_trials] || opts[:max_rounds],
        max_repairs: Keyword.get(opts, :max_repairs, 8)
      })

    "global" ->
      shared

    "greedy" ->
      nil
  end

budget = %Admission{
  workers: workers,
  prefetch_batches: Keyword.get(opts, :prefetch_batches, 2),
  spacecraft_work: 3_000_000,
  batch_work: 3_000_000,
  result_bytes: 32 * 1024 * 1024,
  retained_bytes: Keyword.get(opts, :retained_mib, 192) * 1024 * 1024,
  spool_bytes: 536_870_912,
  opportunity_spool_bytes: if(opts[:discovery_only], do: 8_589_934_592, else: 536_870_912),
  replay_evaluations: 2_000_000_000,
  output_bytes: 4_294_967_296
}

controls = [
  include_samples: false,
  path_kernel: kernel,
  moving_limb: Keyword.get(opts, :moving_limb, not is_nil(kernel)),
  refined_screen: true,
  discovery_sink: :summary,
  verification_sink: :compact_replay,
  admission: budget,
  anchor_step_s: 30,
  coarse_scan_s: 30,
  time_blocks: true,
  search_backend: backend,
  prepare_backend: preparation,
  limb_intervals: Keyword.get(opts, :limb_intervals, true),
  interval_checks: if(Keyword.get(opts, :beam_intervals, true), do: ["reflected_beam"], else: []),
  standby_bounds:
    Keyword.get(opts, :standby_bounds, Keyword.get(opts, :idle_battery_bounds, true)),
  idle_horizon_bounds:
    Keyword.get(opts, :idle_horizon_bounds, Keyword.get(opts, :limb_intervals, true)),
  idle_battery_bounds: Keyword.get(opts, :idle_battery_bounds, true),
  shared_demand: shared,
  discovery_nodes: if(nodes == [], do: [node()], else: nodes)
]

# Stop before route selection. Measure the cost of publishing the actual
# discovery prefix with no proposed windows. A full report also pays for the
# head and the extra bytes of inline windows, measured on completed plans.
defmodule FleetPublicationProbe do
  alias Orbital.MissionAnalysis.{ReportStream, Scratch}

  def measure(store, workers) do
    Scratch.with_directory("orbital-publication-probe-", fn root, _ ->
      results =
        for n <- Enum.uniq([1, workers]) do
          budget = %{store.budget | workers: n}

          raw = %{
            "format" => "mission_analysis.v1",
            "opportunity_search" => %{},
            "scheduling_search" => %{"strategy" => "shared_site_demand"},
            "opportunities" => %{store | budget: budget},
            "selection_decisions" => [],
            "activities" => []
          }

          path = Path.join(root, Integer.to_string(n))

          {us, {report, bytes}} =
            :timer.tc(fn ->
              ReportStream.finish(raw, &Function.identity/1, {:directory, path}, budget)
            end)

          count = report["report_stream"]["counts"]["opportunities"]
          true = count == Enum.sum(Map.values(store.counts))

          %{
            workers: n,
            windows: count,
            bytes: bytes,
            elapsed_ms: us / 1000,
            sha256: report["report_stream"]["sha256"]
          }
        end

      [_] = Enum.uniq_by(results, & &1.sha256)
      results
    end)
  end
end

if opts[:publication_probe] && !opts[:discovery_only],
  do: raise(ArgumentError, "publication probe requires discovery-only")

if opts[:discovery_only] do
  # This budget admits a single batch per spacecraft, so every append is a completed member.
  reference = {Orbital.MissionAnalysis.Opportunity.Runner, :search, 10}
  native = {Orbital.Reflector.Models.Illumination.Search, :decode, 6}

  for {mod, _, _} = mfa <- [reference, native] do
    Code.ensure_loaded!(mod)
    1 = :erlang.trace_pattern(mfa, true, [:call_count])
  end

  calls = fn mfa -> elem(:erlang.trace_info(mfa, :call_count), 1) end
  Process.put(:digest, :crypto.hash_init(:sha256))

  observer = fn rows, acc, times ->
    Process.put(
      :digest,
      :crypto.hash_update(Process.get(:digest), :erlang.term_to_binary(rows, [:deterministic]))
    )

    elapsed = times["elapsed_ms"]

    if acc.batches == size or
         (is_integer(opts[:probe_seconds]) and elapsed >= opts[:probe_seconds] * 1000) do
      times =
        if opts[:publication_probe],
          do:
            Map.put(times, :publication, FleetPublicationProbe.measure(acc.partitions, workers)),
          else: times

      throw(
        {:discovery_complete,
         Map.merge(times, %{
           synthetic_heights: synthetic?,
           processed: acc.batches,
           native_pairs: calls.(native),
           reference_pairs: calls.(reference),
           busy_ms: acc.busy_us / 1000,
           estimate_ms: acc.estimate_us / 1000,
           result_ms: acc.result_us / 1000,
           partition_ms: Orbital.MissionAnalysis.OpportunityPartitions.write_ms(acc.partitions),
           bytes: acc.partitions.bytes,
           evaluations: acc.evaluations,
           fine_scanned_s: acc.scanned_s,
           retained_sha256: Base.encode16(:crypto.hash_final(Process.get(:digest)), case: :lower)
         })}
      )
    end
  end

  try do
    Orbital.MissionAnalysis.SparseDiscovery.Worker.with_observer(observer, fn ->
      Reference.run_profiled!(mission, study, controls)
    end)

    raise "expected partitioned discovery"
  catch
    {:discovery_complete, result} ->
      IO.puts(:json.encode(Map.put(result, :demand_distribution, mission["demand_distribution"])))
  end

  System.halt(0)
end

profile = opts[:profile_first_plan]

if profile do
  true = planner == "bounded" and nodes == []
  Code.require_file("first_plan_profile.exs", __DIR__)
  FirstPlanProfile.start(profile, hd(mission["assets"])["id"])
end

{us, {report, times}} =
  try do
    :timer.tc(fn -> Reference.run_profiled!(mission, study, controls) end)
  after
    if peer, do: :peer.stop(peer)
  end

if profile, do: FirstPlanProfile.finish()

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
        (resource in [nil, :null, "not_enabled"] or
           get_in(resource, ["assets", id, "status"]) == "supported")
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

demand =
  if FleetCoverage.continuous?(opts) do
    unless length(verified) == length(report["activities"]),
      do: raise("coverage includes an unsupported spacecraft")

    report["scheduling_search"]["demand"]
  else
    Orbital.MissionAnalysis.Scheduling.SharedDemand.summary(bookings, specs)
  end

by_id = Map.new(verified, &{&1["opportunity_id"], &1["asset_id"]})

# The compact report omits input provenance. Fingerprint the same pinned table
# used by ReferenceMission separately, outside the planning clock.
alias Orbital.Astro.Environment.SourceBoundProvider
{:ok, dataset} = SourceBoundProvider.load(SourceBoundProvider.checked_in_options())
provenance = SourceBoundProvider.provenance(dataset)

result = %{
  environment: Map.take(provenance, ~w(content_sha256 dataset_semantic_sha256)),
  path_kernel: kernel || :disabled,
  moving_limb: controls[:moving_limb],
  design: design,
  workload: "day-service",
  constellation: mission["constellation"],
  demand_distribution: mission["demand_distribution"],
  tokens_per_spacecraft: hd(mission["assets"])["resource_budgets"]["observation_tokens"],
  limb_intervals: controls[:limb_intervals],
  beam_intervals: controls[:interval_checks] != [],
  idle_horizon_bounds: controls[:idle_horizon_bounds],
  idle_battery_bounds: controls[:idle_battery_bounds],
  standby_bounds: controls[:standby_bounds],
  contested_sites:
    bookings
    |> Enum.group_by(& &1["site"])
    |> Enum.count(fn {_s, bs} ->
      length(Enum.uniq_by(bs, &by_id[&1["id"]])) > 1
    end),
  planner: planner,
  spacecraft: size,
  sites: sites,
  workers: workers,
  resources: Keyword.get(opts, :resources, true),
  elapsed_ms: us / 1000,
  timings: times,
  bookings: length(bookings),
  resolutions: if(FleetCoverage.continuous?(opts), do: FleetCoverage.resolutions(mission), else: :null),
  coverage: demand["coverage"] || :null,
  coverage_met: demand["met_count"] || :null,
  score: demand["weighted_score"],
  credited_s: Enum.sum(Map.values(demand["credited_s"])),
  unmet_s: Enum.sum(Map.values(demand["unmet_s"])),
  synthetic_heights: synthetic?,
  report_sha256:
    Orbital.MissionAnalysis.Support.ReplayCache.digest(report) |> Base.encode16(case: :lower),
  science_sha256:
    Map.take(
      report,
      ~w(activities demand assets relaxed_proposal_score verified_score proposal_score_gap)
    )
    |> Orbital.MissionAnalysis.Support.ReplayCache.digest()
    |> Base.encode16(case: :lower),
  schedule_sha256:
    Base.encode16(:crypto.hash(:sha256, :erlang.term_to_binary(bookings, [:deterministic])),
      case: :lower
    ),
  assets: report["assets"] || [],
  physical_sha256:
    (report["assets"] || [])
    |> Enum.map(&{&1["asset_id"], &1["physical_sha256"]})
    |> Orbital.MissionAnalysis.Support.ReplayCache.digest()
    |> Base.encode16(case: :lower),
  token_rejections:
    Enum.count(
      report["selection_decisions"] || [],
      &(&1["reason"] == "insufficient_resource_budget")
    ),
  relaxed_proposal_score: report["relaxed_proposal_score"] || :null,
  node_count: length(Enum.uniq([node() | nodes]))
}

IO.puts(:json.encode(result))
