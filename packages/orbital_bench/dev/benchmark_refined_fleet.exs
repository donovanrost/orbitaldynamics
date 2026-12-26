Code.require_file("fleet_coverage.exs", __DIR__)
# Run a single size per VM under /usr/bin/time -l to capture peak process RSS.
alias Orbital.MissionReference.{ConstellationScaling, ConstellationBenchmark, ReferenceMission}

alias Orbital.MissionAnalysis.Resource.Runner
[size_arg | flags] = System.argv()
size = String.to_integer(size_arg)

{opts, []} =
  OptionParser.parse!(flags,
    strict: [
      screen: :boolean,
      design: :string,
      thermal: :string,
      array_channel: :string,
      array_shading: :boolean,
      circuit: :boolean,
      circuit_parallel: :integer,
      wheels: :string,
      keep_out_detours: :boolean,
      tracking_arrays: :boolean,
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
      site_index: :boolean,
      sparse: :boolean,
      batch_scan: :boolean,
      sites: :integer,
      duration_s: :integer,
      discovery_workers: :integer,
      requests_per_site: :integer,
      admission: :string,
      journal: :string,
      report_stream: :string,
      partitioned_report: :boolean,
      prepare_nif: :string,
      platform_nif: :string,
      publication_only: :boolean,
      plain_report: :boolean,
      assembled_output: :string,
      discovery_node: :keep,
      shared_sun: :boolean,
      demand_seconds: :integer,
      site_target: :float,
      route_screens: :boolean,
      battery_checkpoints: :boolean,
      reduced_demand: :boolean,
      illumination_nif: :string,
      anchor_step_s: :integer,
      coarse_scan_s: :integer,
      time_blocks: :boolean,
      combine_workers: :boolean,
      elixir_points: :boolean,
      sparse_grid_budget: :integer,
      spacecraft_grid_budget: :integer,
      path_budget: :integer,
      verification_budget: :integer,
      pair_budget: :integer,
      path_cache_entries: :integer,
      profile_path: :boolean,
      profile_memory: :boolean,
      profile_discovery: :boolean,
      interval_shadow: :boolean,
      certified_interiors: :boolean,
      limb_intervals: :boolean,
      beam_intervals: :boolean,
      beam_outcomes: :boolean,
      standby_bounds: :boolean,
      park_dwell: :integer,
      idle_horizon_bounds: :boolean,
      idle_battery_bounds: :boolean
    ]
  )

opts = FleetCoverage.options!(opts)

if opts[:partitioned_report] &&
     (!opts[:report_stream] || opts[:plain_report] ||
        (!opts[:demand_seconds] && !FleetCoverage.continuous?(opts)) || !opts[:admission]),
  do: raise(ArgumentError, "partitioned publication requires a gzip report path, admission and shared demand")

if path = opts[:prepare_nif], do: :ok = Orbital.Astro.Propagators.J2.Batch.load(path)
if path = opts[:platform_nif], do: Orbital.MissionAnalysis.Native.load!(path)

if opts[:spacecraft_grid_budget] && opts[:sparse_grid_budget], do: raise(ArgumentError, "choose one grid budget scope")

if opts[:interval_shadow] && !opts[:illumination_nif],
  do: raise(ArgumentError, "--interval-shadow requires --illumination-nif")

opts = if opts[:interval_shadow], do: Keyword.put_new(opts, :certified_interiors, false), else: opts

worker_names = Keyword.get_values(opts, :discovery_node)
if length(worker_names) > 64, do: raise(ArgumentError, "at most 64 discovery nodes")
nodes = if worker_names == [], do: [node()], else: Enum.map(worker_names, &String.to_atom/1)
for remote <- Enum.uniq(nodes), remote != node() do
  unless Node.connect(remote) == true, do: raise(ArgumentError, "unreachable discovery node #{remote}")
  if opts[:illumination_nif] && :erpc.call(remote, Orbital.Reflector.Models.Illumination.Native, :available, []) != true,
    do: raise(ArgumentError, "load the illumination NIF on #{remote} before starting the benchmark")
end

fused_mfa = {Orbital.Reflector.Models.Illumination.Batch, :fused, 1}

native_mfas = if path = opts[:illumination_nif] do
  Orbital.Reflector.Models.Illumination.Native.load!(path,
    point_backend: if(opts[:elixir_points], do: :elixir, else: :native),
    combine_workers: opts[:combine_workers]
  )

  Code.ensure_loaded!(Orbital.Reflector.Models.Illumination.Batch)
  1 = :erlang.trace_pattern(fused_mfa, true, [:call_count])
  alias Orbital.Reflector.Models.Illumination.Native
  calls = [{Native.KernelV9,:evaluate_one,3},{Native.KernelV9,:evaluate_indexed,3}]
  for mfa <- calls, do: 1 = :erlang.trace_pattern(mfa, true, [:call_count])
  calls
else
  []
end

Code.require_file("refined_fleet_memory.exs", __DIR__)
Code.require_file("refined_fleet_digest.exs", __DIR__)
memory = if opts[:profile_memory], do: RefinedFleetMemory.start()
progress = RefinedFleetMemory.track_progress(System.get_env("ORBITAL_FLEET_PROGRESS_FILE"), opts[:journal])
design = Keyword.get(opts,:design,"illumination")
sites = Keyword.get(opts, :sites, 25)
requests_per_site = Keyword.get(opts, :requests_per_site, 1)

{mission, study} =
  if opts[:duration_s] == 86400 do
    availability =
      if FleetCoverage.continuous?(opts), do: "all-day", else: Keyword.get(opts, :availability, "twilight")
    ConstellationScaling.fleet_day_inputs!(design, size, sites, requests_per_site, availability)
  else
    ConstellationScaling.fleet_inputs!(design, size, sites, requests_per_site)
  end
study =
  if opts[:keep_out_detours] do
    update_in(study, ["attitude", "assets"], fn assets ->
      Map.new(assets, fn {id, config} -> {id, Map.put(config, "keep_out_detours", true)} end)
    end)
  else
    study
  end

# Keep the nominal standby attitude and all body-axis path rules unchanged.
study =
  if opts[:tracking_arrays] do
    drive = %{"joints" => [%{
      "axis_body" => [0, 1, 0], "min_deg" => -170, "max_deg" => 170,
      "max_rate_deg_s" => 1, "max_accel_deg_s2" => 0.2, "park_deg" => 0, "initial_deg" => 0
    }]}
    update_in(study, ["resources", "assets"], fn assets ->
      Map.new(assets, fn {id, models} ->
        rows = Enum.map(models, fn
          %{"model" => "battery"} = row ->
            update_in(row, ["configuration", "generation", "panels"], fn [panel] ->
              [Map.put(panel, "drive", drive)]
            end)
          row -> row
        end)
        {id, rows}
      end)
    end)
  else
    study
  end

study =
  if arm = opts[:thermal] do
    phases = Map.new(Orbital.MissionAnalysis.Resource.Model.phases(), &{&1, 0.0})

    Enum.reduce(mission["assets"], study, fn %{"id" => id}, acc ->
      [battery] = acc["resources"]["assets"][id]

      {model, config, params} =
        case arm do
          "single" ->
            {"thermal",
             %{
               "initial_temperature_k" => 290.0,
               "heat_capacity_j_k" => 8000.0,
               "sink_temperature_k" => 260.0,
               "conductance_w_k" => 0.5,
               "minimum_temperature_k" => 200.0,
               "maximum_temperature_k" => 400.0,
               "phase_heat_w" => phases
             }, %{"thermal_heat_w" => 10.0, "thermal_rejection_w_k" => 0.0}}

          "network" ->
            generation = battery["configuration"]["generation"]

            environment =
              generation
              |> Map.take(~w(shadow_model event_search solar_radius_km solar_distance_km))
              |> Map.merge(%{
                "irradiance_w_m2" => 1361.0,
                "albedo" => 0.3,
                "olr_w_m2" => 237.0,
                "space_temperature_k" => 3.0
              })

            ids = ~w(pack bus payload radiator)

            nodes =
              for {name, capacity, survival, operating} <- [
                    {"pack", 2500.0, [253, 333], [273, 313]},
                    {"bus", 4000.0, [233, 353], [253, 333]},
                    {"payload", 1000.0, [233, 343], [263, 318]},
                    {"radiator", 1500.0, [180, 380], [200, 360]}
                  ] do
                %{
                  "id" => name,
                  "heat_capacity_j_k" => capacity,
                  "initial_temperature_k" => if(name == "pack", do: 273.05, else: 280.0),
                  "survival" => survival,
                  "operating" => operating
                }
              end

            edges =
              for name <- ids -- ["bus"],
                  do: %{
                    "from" => "bus",
                    "to" => name,
                    "conductance_w_k" => 1.0,
                    "exchange_area_m2" => 0.01
                  }

            {"thermal_network",
             %{
               "nodes" => nodes,
               "couplings" => edges,
               "environment" => environment,
               "surfaces" => [
                 %{
                   "node" => "radiator",
                   "normal_body" => [1, 0, 0],
                   "area_m2" => 0.065,
                   "absorptivity" => 0.2,
                   "emissivity" => 0.85
                 }
               ],
               "heaters" => [
                 %{
                   "node" => "pack",
                   "id" => "heater",
                   "on_k" => 280.0,
                   "off_k" => 285.0,
                   "initially_on" => false,
                   "power_w" => 8.0
                 }
               ],
               "battery_resource_id" => battery["id"],
               "absolute_tolerance_k" => 0.001,
               "max_substeps_per_interval" => 64,
               "phase_heat_w" => Map.new(phases, fn {k, _} -> {k, %{}} end)
             },
             %{
               "network_heat_w" => %{"bus" => 10.0},
               "network_operating" => ids,
               "network_rejection_w_k" => %{}
             }}
        end

      acc
      |> update_in(
        ["resources", "assets", id],
        &(&1 ++ [%{"id" => "thermal", "model" => model, "configuration" => config}])
      )
      |> update_in(["path_constraints", "assets", id, "modes"], fn modes ->
        Map.new(modes, fn {key, mode} ->
          settings =
            if arm == "network" and key == "standby",
              do: Map.update!(params, "network_operating", &List.delete(&1, "payload")),
              else: params

          {key, Map.merge(mode, settings)}
        end)
      end)
    end)
  else
    study
  end

# At 353 K and normal incidence the fresh field delivers 817.34 W at MPP.
# The regulated bus is set to its 353 K irradiated maximum-power voltage.
study =
  if kind = opts[:array_channel] do
    record = Application.app_dir(:orbital_components, "priv/examples/solar_cell.json")
             |> File.read!() |> :json.decode()
    limits = case kind do
      "mppt" -> %{"min_v" => 10, "max_v" => 60, "tracking_efficiency" => 0.99}
      "det_bus" -> %{"bus_v" => 29.887}
      "battery_bus" -> %{}
    end
    string = %{"channel" => "main", "count" => 48, "cells_per_group" => 8,
      "mask" => [1, 1], "temperature_k" => 353, "harness_ohm" => 0.08,
      "blocking_v" => 0.35, "bypass_v" => 0.5}
    update_in(study, ["resources", "assets"], fn assets ->
      Map.new(assets, fn {id, rows} ->
        models = Enum.map(rows, fn
          %{"model" => "battery"} = row ->
            update_in(row, ["configuration", "generation"], fn g ->
              [p] = g["panels"]
              panel = Map.take(p, ~w(id normal_body drive)) |> Map.merge(%{"area_m2" => 2.4, "strings" => [string]})
              channel = Map.merge(limits, %{"id" => "main", "kind" => kind, "conversion_efficiency" => g["bus_efficiency"]})
              channel = if kind == "battery_bus", do: Map.take(channel, ~w(id kind)), else: channel
              design = if opts[:array_shading] do
                n = Orbital.Foundation.Arguments.unit!(p["normal_body"],"normal")
                axis = if abs(elem(n,2))<0.9, do: {0,0,1}, else: {0,1,0}
                u = Orbital.Foundation.Arguments.unit!(Orbital.Foundation.Vector3.cross(axis,n),"u")
                v = Orbital.Foundation.Vector3.cross(n,u)
                center = Orbital.Foundation.Vector3.add(Orbital.Foundation.Vector3.scale(n,0.25),Orbital.Foundation.Vector3.scale(u,0.43))
                box = %{"shape"=>"box","frame"=>"body","id"=>"mast","axes"=>[Tuple.to_list(u),Tuple.to_list(v)],
                  "center_m"=>Tuple.to_list(center),"size_m"=>[0.08,0.06,0.12]}
                wire = Map.merge(string,%{"groups_m"=>[[-0.4,-1.2,0,-1.15],[0,-1.2,0.4,-1.15]],
                  "copy_pitch_m"=>[0,0.05],"cell_grid"=>[8,1]})
                installed = Map.merge(panel,%{"origin_body_m"=>[0,0,0],"outline_m"=>[-0.4,-1.2,0.4,1.2],
                  "in_plane_body"=>Tuple.to_list(u),"strings"=>[wire]})
                %{"panels"=>[installed],"channels"=>[channel],"structure"=>[box],"group_illumination"=>"minimum_cell"}
              else
                %{"panels" => [panel], "channels" => [channel]}
              end
              Orbital.MissionReference.Design.SolarCell.configuration!(record,
                design, Map.drop(g, ~w(panels kind bus_efficiency)))
            end)
          row -> row
        end)
        {id, models}
      end)
    end)
  else
    study
  end

study =
  if opts[:circuit] do
    record = Application.app_dir(:orbital_components, "priv/examples/circuit_cell.json")
             |> File.read!() |> :json.decode()
    design = %{"series" => 7, "parallel" => Keyword.get(opts, :circuit_parallel, 4), "charge_converter_efficiency" => 0.9,
               "discharge_converter_efficiency" => 0.9}
    design = if opts[:array_channel] == "battery_bus", do: Map.take(design, ~w(series parallel)), else: design
    linked = opts[:thermal] == "network"

    update_in(study, ["resources", "assets"], fn assets ->
      Map.new(assets, fn {id, rows} ->
        models = Enum.map(rows, fn
          %{"model" => "battery", "configuration" => c} = row ->
            inputs = Map.take(c, ~w(generation phase_load_w))
                     |> Map.put("initial_soc", c["initial_wh"] / c["capacity_wh"])
                     |> Map.put("max_depth_of_discharge", 1 - c["reserve_wh"] / c["capacity_wh"])
            inputs = if linked, do: inputs, else: Map.put(inputs, "temperature_k", 298)
            %{row | "configuration" => Orbital.MissionReference.Design.Cell.configuration!(record, design, inputs)}

          %{"model" => "thermal_network"} = row ->
            put_in(row, ["configuration", "battery_node"], "pack")

          row -> row
        end)
        {id, models}
      end)
    end)
  else
    study
  end

# Compare timing against an identical sampled resource workload. Every motion
# phase remains a grid boundary even with a one-minute idle cadence.
study =
  case opts[:wheels] do
    nil -> study
    "battery" -> put_in(study, ["resources", "sample_steps_s"], [60])
    mode when mode in ["resource", "timing"] ->
      wheel = %{
        "id" => "wheels",
        "model" => "reaction_wheels",
        "configuration" => %{
          "wheel_axes_body" => [[1, 0, 0], [0, 1, 0], [0, 0, 1]],
          "inertia_tensor_kg_m2" => [[50, 0, 0], [0, 50, 0], [0, 0, 50]],
          "initial_momentum_nms" => [0.08, -0.12, 0.15],
          "momentum_capacity_nms" => [1.95, 1.95, 1.95],
          "max_motor_torque_nm" => [0.18, 0.18, 0.18],
          "disturbance_torque_body_nm" => [0, 0, 1.0e-6],
          "max_unload_torque_body_nm" => [0, 0, 0],
          "unload_modes" => %{}
        }
      }

      study = put_in(study, ["resources", "sample_steps_s"], [60])
      Enum.reduce(mission["assets"], study, fn %{"id" => id}, acc ->
        acc = update_in(acc, ["resources", "assets", id], &(&1 ++ [wheel]))
        if mode == "timing",
          do: put_in(acc, ["attitude", "assets", id, "wheel_timing_resource_id"], "wheels"),
          else: acc
      end)
    _ -> raise ArgumentError, "expected --wheels battery, resource or timing"
  end

# Extend request close times and the terminal boundary with the ephemeris.
duration = Keyword.get(opts, :duration_s, mission["duration_s"])
unless duration in 250..86_400, do: raise(ArgumentError, "expected a 250..86400 second study")
delta = duration - mission["duration_s"]

mission = %{
  mission
  | "duration_s" => duration,
    "requests" =>
      Enum.map(mission["requests"], &Map.update!(&1, "ends_at_s", fn stop -> stop + delta end))
}

mission = if target = opts[:site_target] do
  update_in(mission, ["requests"], fn rs ->
    Enum.map(rs,&put_in(&1,["parameters","site_service","target","value"],target))
  end)
else
  mission
end

study = update_in(study, ["horizon", "ends_at_s"], &(&1 + delta))
study =
  if dwell = opts[:park_dwell] do
    unless duration == 86400 and dwell >= 0, do: raise(ArgumentError, "invalid fleet-day park dwell")

    update_in(study, ["attitude", "assets"], fn assets ->
      Map.new(assets, fn {id, config} ->
        {id, put_in(config, ["wait_policy", "park_minimum_dwell_s"], dwell)}
      end)
    end)
  else
    study
  end

beam? = Keyword.get(opts, :beam_intervals, false)
idle? = Keyword.get(opts, :idle_battery_bounds, false)
limb? = Keyword.get(opts, :keep_out_detours, false) or idle? or beam? or Keyword.get(opts, :limb_intervals, false) or Keyword.get(opts, :idle_horizon_bounds, false)
screen = opts[:sparse] == true || limb? || Keyword.get(opts, :screen, false)
shared_sun = Keyword.get(opts, :shared_sun, false)

study =
  if shared_sun, do: put_in(study, ["path_constraints", "reuse_sun_checks"], true), else: study

study =
  Enum.reduce(
    [path_budget: "max_evaluations", path_cache_entries: "max_cached_results"],
    study,
    fn {option, field}, acc ->
      if Keyword.has_key?(opts, option),
        do: put_in(acc, ["path_constraints", field], opts[option]),
        else: acc
    end
  )

study =
  if limit = opts[:verification_budget] do
    Enum.reduce(~w(attitude path_constraints resources), study, fn section, acc ->
      put_in(acc, [section, "max_evaluations"], limit)
    end)
  else
    study
  end

study =
  if opts[:pair_budget],
    do: put_in(study, ["opportunity_search", "max_evaluations"], opts[:pair_budget]),
    else: study

controls =
  if screen,
    do: [
      include_samples: false,
      refined_screen: true,
      discovery_sink: if(opts[:sparse], do: :summary),
      site_index: Keyword.get(opts, :site_index, true),
      limb_intervals: limb?,
      interval_checks: if(beam?, do: ["reflected_beam"], else: []),
      standby_bounds: Keyword.get(opts, :standby_bounds, idle?),
      idle_horizon_bounds: Keyword.get(opts, :idle_horizon_bounds, limb?),
      idle_battery_bounds: idle?
    ],
    else: [include_samples: false]

controls = if opts[:platform_nif], do: Keyword.merge(controls, path_kernel: :native, moving_limb: true), else: controls
controls = if opts[:prepare_nif], do: Keyword.put(controls, :prepare_backend, :native), else: controls
workers = Keyword.get(opts, :discovery_workers, 1)
batch_scan = Keyword.get(opts, :batch_scan, true)

controls =
  Keyword.merge(controls,
    discovery_workers: workers,
    discovery_nodes: nodes,
    batch_scan: batch_scan,
    sparse_grid_budget: if(opts[:spacecraft_grid_budget], do: {:per_spacecraft, opts[:spacecraft_grid_budget]}, else: opts[:sparse_grid_budget])
  )

controls =
  Keyword.merge(controls, Keyword.take(opts, [:anchor_step_s, :coarse_scan_s, :time_blocks, :certified_interiors]))

controls = if opts[:admission] do
  budget = opts[:admission] |> ReferenceMission.load!() |> Orbital.MissionAnalysis.Admission.from_map!()
  if workers != budget.workers or opts[:spacecraft_grid_budget] || opts[:sparse_grid_budget], do: raise(ArgumentError, "conflicting budget controls")
  controls |> Keyword.drop([:discovery_workers, :sparse_grid_budget]) |> Keyword.put(:admission, budget)
else
  controls
end

controls = if opts[:admission] && duration == 86400, do: Keyword.put(controls, :verification_sink, :compact_replay), else: controls

if opts[:reduced_demand] && (duration != 86400 || !opts[:demand_seconds]) do
  raise ArgumentError, "--reduced-demand requires a fleet day and --demand-seconds"
end

{controls, mission} =
  if demand = opts[:demand_seconds] do
    sites =
      Map.new(mission["requests"], fn r ->
        site = r["site_id"] || r["target"]["id"]
        "site-" <> index = site
        active = !opts[:reduced_demand] || rem(String.to_integer(index), 16) < 2
        {site, %{"service" => %{"kind"=>"time_at_target","seconds"=>if(active, do: demand, else: 0)}, "priority" => r["value"]}}
      end)

    mission =
      if opts[:reduced_demand] do
        update_in(mission, ["demand_distribution"], &Map.merge(&1, %{
          "active_site_rule" => "zero-based site index modulo 16 is 0 or 1",
          "active_site_count" => Enum.count(sites, fn {_, spec} -> spec["service"]["seconds"] > 0 end),
          "active_site_demand_s" => demand,
          "other_site_demand_s" => 0
        }))
      else
        mission
      end

    shared = %{
      sites: sites,
      site_change_s: 2,
      workers: workers,
      route_screens: Keyword.get(opts, :route_screens, true),
      battery_checkpoints: Keyword.get(opts, :battery_checkpoints, true)
    }

    {Keyword.put(controls, :shared_demand, shared), mission}
  else
    {controls, mission}
  end

{mission, study, controls} =
  if FleetCoverage.continuous?(opts) do
    {m, s, shared} = FleetCoverage.prepare(mission, study, opts, workers)
    {m, s, Keyword.put(controls, :shared_demand, shared)}
  else
    {mission, study, controls}
  end

RefinedFleetMemory.demand(progress, controls[:shared_demand])

# One VM per run. OTP call-time counters avoid copying arguments or report terms.
# Separate the initial J2 integrations and final resource replay. OTP charges
# nested traced callees separately from their caller.
probes = [
  if(opts[:sparse],
    do: {Orbital.MissionReference.TrajectoryBlocks, :propagate!, 6},
    else: {ReferenceMission, :propagate_reference!, 2}
  ),
  if(opts[:sparse],
    do: {Orbital.MissionAnalysis.SparseDiscovery, :run, 12},
    else: {Orbital.MissionAnalysis, :analyze_pairs, 10}
  ),
  {Orbital.MissionAnalysis, :schedule_selected, 9},
  {Runner, :finish, 5}
]

for {m, _, _} = mfa <- probes do
  Code.ensure_loaded!(m)
  1 = :erlang.trace_pattern(mfa, true, [:call_time])
end

certificate_mfa = {Orbital.Reflector.Models.Illumination.Discovery.NativeIntervals, :interiors, 5}
Code.ensure_loaded!(elem(certificate_mfa, 0))
1 = :erlang.trace_pattern(certificate_mfa, true, [:call_count])

# Only trace the fixed fixture's actual callbacks. Arity-only messages keep
# states, sessions and the growing planner cache out of the tracer mailbox.
defmodule RefinedFleetPathProfile do
  alias Orbital.{Reflector.Models.Illumination, MissionAnalysis.Path}
  alias Orbital.{MissionAnalysis.Path.Checks.Angular, Reflector.Path.Checks.ReflectedBeam}

  # Persistence is measured on one time-ordered cadence per terminal hold.
  # Callback counts also include cache misses on other cadences and in slews.
  def first_path_failures(decisions) do
    for decision <- decisions,
        attempt <- get_in(decision, ["attitude_assessment", "attempts"]) || [],
        {scope, path} <- attempt["path_checks"] || %{},
        path["status"] in ["violated", "unknown"] do
      reasons =
        Enum.flat_map(path["levels"] || [], fn level ->
          rules =
            case level["first_issue"] do
              %{"rules" => rows} -> rows
              _ -> []
            end
          List.wrap(level["reason"]) ++
            for(rule <- rules, rule["status"] in ["violated", "unknown"], do: rule["rule_id"])
        end)

      {scope, path["status"], Enum.sort(Enum.uniq(reasons))}
    end
    |> Enum.frequencies()
    |> Enum.sort()
    |> Enum.map(fn {{scope, status, causes}, count} ->
      %{"scope" => scope, "status" => status, "causes" => causes, "count" => count}
    end)
  end

  def hold_outcomes(report) do
    runs =
      for {_id, asset} <- report["attitude_planning"]["horizon_coverage"]["assets"],
          plan = asset["terminal_motion"],
          is_map(plan),
          {a, b, _} <-
            List.wrap(Orbital.MissionAnalysis.Path.Clearance.terminal_hold(plan)),
          level <-
            List.wrap(
              Enum.min_by(
                asset["terminal_path_evidence"]["levels"] || [],
                & &1["sample_step_s"],
                fn -> nil end
              )
            ),
          reduce: %{} do
        acc ->
          proofs = asset["terminal_path_evidence"]["beam_interval_proofs"] || []

          samples =
            for row <- level["samples"] || [],
                t = row["epoch_s"],
                t >= a and t <= b,
                rule <- row["rules"],
                rule["rule_id"] == "reflected_beam" do
              reason =
                if Map.has_key?(rule, "beam_interval_proof_index") do
                  case Enum.fetch!(proofs, rule["beam_interval_proof_index"])["method"] do
                    "fixed_hold_reflected_cone_misses_body" -> "certified_cone_misses_body"
                    "all_exclusion_regions_below_horizon" -> "certified_regions_below_horizon"
                  end
                else
                  reasons(rule["checks"])
                end

              {t, reason}
            end

          samples
          |> Enum.chunk_by(&elem(&1, 1))
          |> Enum.reduce(acc, fn run, rows ->
            {start, reason} = hd(run)
            {stop, _} = List.last(run)
            item = {length(run), stop - start}
            Map.update(rows, reason, [item], &[item | &1])
          end)
      end

    Map.new(runs, fn {reason, spans} ->
      durations = spans |> Enum.map(&elem(&1, 1)) |> Enum.sort()
      n = length(spans)
      median = (Enum.at(durations, div(n - 1, 2)) + Enum.at(durations, div(n, 2))) / 2

      {reason,
       %{
         "samples" => Enum.sum(for {count, _} <- spans, do: count),
         "runs" => n,
         "median_s" => median,
         "max_s" => List.last(durations)
       }}
    end)
  end

  defp reasons(checks),
    do:
      checks
      |> Enum.map(&Map.fetch!(&1, "reason"))
      |> Enum.uniq()
      |> Enum.sort()
      |> Enum.join(" + ")

  def start(outcomes?) do
    tracer = spawn_link(fn -> collect("scheduling", %{}, %{}) end)

    probes = [
      {{Path.Runner, :begin_horizon, 1}, [{:_, [], [{:message, :horizon}]}]},
      {{Angular, :evaluate, 4},
       [
         {[:_, :_, :_, %{kind: :"$1"}], [], [{:message, :"$1"}]}
       ]},
      {{ReflectedBeam, :evaluate, 4},
       [
         {[:_, :_, %{"parameters" => %{"optical_behavior" => "blocked_by_assumption"}}, :_], [],
          [{:message, "reflected_beam_blocked"}]},
         {[:_, :_, %{"parameters" => %{"optical_behavior" => "reflecting"}}, :_], [],
          [{:message, "reflected_beam_reflecting"}]},
         {:_, [], [{:message, "reflected_beam_other"}]}
       ]},
      {{Illumination, :activity_mode, 2}, [{:_, [], [{:message, "service_mode"}]}]}
    ]

    for {{m, _, _} = mfa, spec} <- probes do
      Code.ensure_loaded!(m)

      spec =
        if outcomes? and m == ReflectedBeam do
          for {head, guards, actions} <- spec, do: {head, guards, [{:return_trace} | actions]}
        else
          spec
        end

      1 = :erlang.trace_pattern(mfa, spec, [:local])
    end

    :erlang.trace(self(), true, [:call, :arity, {:tracer, tracer}])
    tracer
  end

  def finish(tracer) do
    ref = :erlang.trace_delivered(self())

    receive do
      {:trace_delivered, _, ^ref} -> :ok
    end

    send(tracer, {:finish, self()})

    receive do
      {:counts, counts} -> counts
    end
  end

  defp collect(phase, counts, outcomes) do
    receive do
      {:trace, _, :call, _, :horizon} ->
        collect("final_horizon", counts, outcomes)

      {:trace, _, :call, _, rule} when is_binary(rule) ->
        counts =
          Map.update(counts, phase, %{rule => 1}, fn rows ->
            Map.update(rows, rule, 1, &(&1 + 1))
          end)

        collect(phase, counts, outcomes)

      {:trace, _, :return_from, {ReflectedBeam, :evaluate, 4}, {:ok, result}} ->
        key = reasons(Enum.map(result.checks, & &1.details))

        outcomes =
          Map.update(outcomes, phase, %{key => 1}, fn rows ->
            Map.update(rows, key, 1, &(&1 + 1))
          end)

        collect(phase, counts, outcomes)

      {:finish, caller} ->
        send(caller, {:counts, {counts, outcomes}})
    end
  end
end

tracer =
  if opts[:profile_path] || opts[:beam_outcomes] do
    RefinedFleetPathProfile.start(opts[:beam_outcomes] == true)
  else
    :erlang.trace(self(), true, [:call])
    nil
  end

profile =
  if opts[:profile_discovery] do
    Code.require_file("refined_discovery_profile.exs", __DIR__)
    RefinedDiscoveryProfile.start()
  end

started = System.monotonic_time(:millisecond)

defmodule RefinedFleetSummary do
  def measure(summary, report, mission, study, opts, memory) do
    summary = if file = opts[:assembled_output] do
      RefinedFleetMemory.record_output_phase("assembled_json_publication")
      {us, :ok} = :timer.tc(fn -> File.write!(file, [:json.encode(report), "\n"], [:exclusive]) end)
      RefinedFleetMemory.record_output_phase("benchmark_hashes")
      put_in(summary, ["timings", "assembled_json_publication_ms"], us / 1000)
    else
      summary
    end
    RefinedFleetMemory.phase(memory, "benchmark_hashes")

    decisions =
      Map.take(
        report,
        ~w(requests opportunities activities selection_decisions remaining_resource_budgets)
      )

    result = %{
      "status" => "completed",
      # Hash one pair at a time to avoid a serialized copy of the entire fleet report.
      "analysis_sha256" =>
        if(opts[:sparse],
          do: :null,
          else:
            report["analyses"]
            |> Enum.reduce(:crypto.hash_init(:sha256), fn row, digest ->
              :crypto.hash_update(digest, :erlang.term_to_binary(row, [:deterministic]))
            end)
            |> :crypto.hash_final()
            |> Base.encode16(case: :lower)
        ),
      "timings" => summary["timings"],
      "planning_status" => summary["planning_status"],
      "path_evaluations" =>
        get_in(report, ["attitude_planning", "path_constraints", "rule_evaluation_count"]),
      "resource_status" => summary["resource_status"],
      "weighted_service_score" =>
        get_in(report, ["scheduling_search", "demand", "weighted_score"]) || :null,
      "proposed_bookings" => get_in(report, ["scheduling_search", "proposed_count"]) || :null,
      "booking_outcomes" => Enum.frequencies_by(report["selection_decisions"], & &1["reason"]),
      "first_path_failures" => RefinedFleetPathProfile.first_path_failures(report["selection_decisions"]),
      "placement_failures" =>
        Enum.frequencies(
          for d <- report["selection_decisions"],
              attempt <- get_in(d, ["attitude_assessment", "attempts"]) || [],
              reason = attempt["reason_code"],
              do: reason
        ),
      "demand_per_site_s" => opts[:demand_seconds] || :null,
      "resolutions" => if(FleetCoverage.continuous?(opts), do: FleetCoverage.resolutions(mission), else: :null),
      "coverage" => get_in(report, ~w(scheduling_search demand coverage)) || :null,
      "coverage_met" => get_in(report, ~w(scheduling_search demand met_count)) || :null,
      "idle_battery_certificates" =>
        Enum.sum(
          for {_id, asset} <- report["attitude_planning"]["resource_feasibility"]["assets"] do
            Enum.count(asset["models"] || [], &Map.has_key?(&1, "reserve_certificate"))
          end
        ),
      "resource_evaluations" => summary["resource_model_evaluation_count"],
      "horizon_asset_status_counts" =>
        Enum.frequencies_by(report["attitude_planning"]["horizon_coverage"]["assets"], fn {_, row} ->
          row["status"]
        end),
      "fine_scanned_pair_s" => get_in(report, ["sparse_discovery", "fine_scanned_pair_s"]) || :null,
      "window_pair_s" => Enum.sum(for w <- report["opportunities"], do: w["ends_at_s"] - w["starts_at_s"]),
      "opportunities" => summary["opportunity_count"],
      "scheduled" => summary["scheduled_count"],
      "screened_pairs" =>
        get_in(report, ["sparse_discovery", "indexed_exclusions"]) ||
          Enum.count(
            report["analyses"],
            &get_in(&1, ["opportunity_evidence", "refined_visibility_bound"])
          ),
      "certified_interiors" => Keyword.get(opts, :certified_interiors,
        opts[:sparse] == true and is_integer(opts[:coarse_scan_s]) and
          Orbital.Reflector.Models.Illumination.Native.available() and
          study["refinement"]["tracking_lookback_s"] >= 1 and
          trunc(study["refinement"]["tracking_lookback_s"]) == study["refinement"]["tracking_lookback_s"]),
      "window_boundaries_sha256" =>
        report["opportunities"]
        |> Enum.map(&Map.take(&1, ~w(id asset_id request_id starts_at_s ends_at_s)))
        |> :erlang.term_to_binary([:deterministic])
        |> then(&:crypto.hash(:sha256, &1))
        |> Base.encode16(case: :lower),
      "plan_except_window_sample_counts_sha256" => RefinedFleetDigest.plan(report),
      "window_schedule_sha256" =>
        Base.encode16(
          :crypto.hash(
            :sha256,
            :erlang.term_to_binary(Map.delete(decisions, "requests"), [:deterministic])
          ),
          case: :lower
        ),
      "evaluations" => summary["opportunity_evaluation_count"],
      "decisions_sha256" =>
        Base.encode16(:crypto.hash(:sha256, :erlang.term_to_binary(decisions, [:deterministic])),
          case: :lower
        )
    }

    result =
      if opts[:interval_shadow] do
        Code.require_file("refined_interval_shadow.exs", __DIR__)
        anchor_step = opts[:anchor_step_s] || study["resolution_level"]["max_step_s"]
        stats = apply(RefinedIntervalShadow, :run, [mission, study, anchor_step, report])

        if (stats["scalar_disagreements"] || 0) > 0 or
             (stats["excluded_window_s"] || 0) > 1.0e-5 or
             abs(stats["uncovered_window_s"]) > 1.0e-5 do
          raise "interval classifier disagrees with reference: #{inspect(stats)}"
        end

        Map.put(result, "interval_shadow", stats)
      else
        result
      end

    RefinedFleetMemory.phase(memory, "attitude_report_hash")

    result =
      Map.put(result, "physics_sha256", RefinedFleetDigest.physics(report["attitude_planning"]))

    if opts[:beam_outcomes] do
      RefinedFleetMemory.phase(memory, "beam_diagnostics")
      Map.put(result, "hold_outcomes", RefinedFleetPathProfile.hold_outcomes(report))
    else
      result
    end
  end
end

# Sample aggregate process time in the transition constructor for the
# three matched resource experiments. Report it separately from wall time.
motion_mfa = {Orbital.Attitude.Motion, :transition, 4}
if opts[:wheels] do
  Code.ensure_loaded!(Orbital.Attitude.Motion)
  :erlang.trace(:all, true, [:call])
  1 = :erlang.trace_pattern(motion_mfa, true, [:call_time])
end

result =
  try do
    if file = opts[:report_stream] do
      partial = file <> ".partial"
      try do
        {total_us, {{manifest, times}, stages}} = :timer.tc(fn ->
          Orbital.MissionAnalysis.Budget.with_stage_times(fn ->
            run = fn sink ->
              opts = Keyword.put(controls, :report_sink, sink)
              RefinedFleetMemory.trace_routes(progress, fn ->
                Orbital.MissionReference.Attitude.Reference.run_profiled!(mission, study, opts)
              end)
            end
            if opts[:partitioned_report] do
              run.({:directory, file})
            else
              File.open!(partial, [:write, :exclusive, :binary, :delayed_write], fn io ->
                writer = &IO.binwrite(io, &1)
                run.(if opts[:plain_report], do: writer, else: {:gzip, writer})
              end)
            end
          end)
        end)
        native = Map.get(stages, "path_native_decisions", 0)
        charged = Enum.sum(for {"sampled_path_" <> _ = key, n} <- stages, String.ends_with?(key, "_charged"), do: n)
        if opts[:platform_nif] && native == 0 do
          IO.warn("path kernel requested but no fixed-hold decisions ran natively")
        end
        times = times
          |> Map.put("verification_stages", stages)
          |> Map.put("native_path_decisions", native)
          |> Map.put("scalar_sample_charges", charged - native)
        unless opts[:partitioned_report], do: File.rename!(partial, file)
        times = Map.put(times, "total_ms", total_us / 1000)
        if opts[:publication_only] do
          stream = manifest["report_stream"]
          bytes = if opts[:partitioned_report],
            do: Enum.sum_by(File.ls!(file), &File.stat!(Path.join(file, &1)).size),
            else: File.stat!(file).size
          if bytes != stream["bytes"], do: raise("published file size differs from manifest")
          bookings = manifest["activities"]
          credited = Enum.sum(for a <- bookings, do: a["ends_at_s"] - a["starts_at_s"])
          %{"status" => "completed", "report_stream" => stream, "timings" => times,
            "scheduled_beam_seconds" => credited, "bookings" => length(bookings),
            "schedule_sha256" => Orbital.Artifact.Encoding.content_digest(bookings),
            "design_sha256" => mission["constellation"]["design_sha256"], "state_sha256" => mission["constellation"]["state_sha256"]}
          |> Map.merge(FleetCoverage.publication_target(opts, mission))
        else
          RefinedFleetMemory.phase(memory, "report_reconstruction")
          report = Orbital.MissionAnalysis.ReportStream.read!(file)
          RefinedFleetSummary.measure(ConstellationBenchmark.summarize(report, times), report, mission, study, opts, memory)
        end
      after
        unless opts[:partitioned_report], do: File.rm(partial)
      end
    else
      {summary, report} = ConstellationBenchmark.run_case!(mission, study, size, controls)
      RefinedFleetSummary.measure(summary, report, mission, study, opts, memory)
    end
  rescue
    e in Orbital.MissionAnalysis.Admission.Rejection ->
      %{"status" => "admission_rejected", "budget" => to_string(e.budget),
        "scope" => inspect(e.scope), "unit" => to_string(e.unit), "stage" => to_string(e.stage),
        "required" => e.required, "limit" => e.limit, "hint" => e.hint}
    e -> %{"status" => "failed", "reason" => Exception.message(e)}
  end

result =
  if opts[:wheels] do
    {:call_time, rows} = :erlang.trace_info(motion_mfa, :call_time)
    :erlang.trace_pattern(motion_mfa, false, [:call_time])
    :erlang.trace(:all, false, [:call])
    Map.merge(result, %{
      "wheel_experiment" => opts[:wheels],
      "transition_calls" => Enum.sum(for {_, n, _, _} <- rows, do: n),
      "transition_process_ms" => Enum.sum(for {_, _, s, us} <- rows, do: s * 1000 + us / 1000)
    })
  else
    result
  end

result =
  if profile do
    counts = RefinedDiscoveryProfile.finish(profile)

    rows =
      for {{phase, cost}, samples} <- Enum.sort(counts),
          do: %{phase: phase, cost: cost, samples: samples}

    Map.put(result, "discovery_worker_stack_samples", rows)
  else
    result
  end

result =
  if tracer do
    {counts, outcomes} = RefinedFleetPathProfile.finish(tracer)
    total = Enum.sum(for {_phase, rules} <- counts, {_rule, n} <- rules, do: n)

    if result["status"] == "completed" and total != result["path_evaluations"],
      do: raise("path trace count disagrees with planner accounting")

    result =
      if opts[:beam_outcomes],
        do: Map.put(result, "beam_callback_outcomes", outcomes),
        else: result

    Map.merge(result, %{"path_callbacks" => counts, "traced_path_evaluations" => total})
  else
    result
  end

result =
  if memory do
    peaks = RefinedFleetMemory.finish(memory)

    result
    |> Map.put("sampled_peak_rss_bytes", peaks.rss)
    |> Map.put("sampled_peak_coordinator_bytes", peaks.coordinator)
    |> Map.put("sampled_peak_worker_process_bytes", peaks.workers)
  else
    result
  end

if progress, do: RefinedFleetMemory.stop_progress(progress)

clocks =
  for mfa <- probes do
    {:call_time, times} = :erlang.trace_info(mfa, :call_time)
    Enum.sum(for {_, _, sec, us} <- times, do: sec * 1000 + us / 1000)
  end

[propagation, discovery, scheduling, replay] = clocks

IO.puts(
  :json.encode(
    Map.merge(result, %{
      "assets" => size,
      "anchor_step_s" => opts[:anchor_step_s] || study["resolution_level"]["max_step_s"],
      "coarse_scan_s" => opts[:coarse_scan_s] || :null,
      "time_blocks" => opts[:time_blocks] == true,
      "interior_certificate_builds" => elem(:erlang.trace_info(certificate_mfa, :call_count), 1),
      "batch_counter_scope" => "coordinator_vm",
      "combined_batches" =>
        if(opts[:combine_workers],
          do: elem(:erlang.trace_info(fused_mfa, :call_count), 1),
          else: 0
        ),
      "native_batches" =>
        if(opts[:illumination_nif],
          do: Enum.sum(for mfa <- native_mfas, do: elem(:erlang.trace_info(mfa, :call_count), 1)),
          else: 0
        ),
      "spacecraft_grid_budget" => opts[:spacecraft_grid_budget] || :null,
      "sparse_grid_budget" => opts[:sparse_grid_budget] || :null,
      "pair_budget" => study["opportunity_search"]["max_evaluations"],
      "path_budget" => study["path_constraints"]["max_evaluations"],
      "path_cache_entries" => study["path_constraints"]["max_cached_results"] || :null,
      "batch_scan" => batch_scan,
      "sites" => Keyword.get(opts, :sites, 25),
      "requests" => length(mission["requests"]),
      "demand_distribution" => mission["demand_distribution"] || :null,
      "duration_s" => duration,
      "discovery_workers" => workers,
      "discovery_nodes" => Enum.map(nodes, &Atom.to_string/1),
      "screen" => screen,
      "sparse" => opts[:sparse] == true,
      "site_index" => screen and Keyword.get(opts, :site_index, true),
      "shared_sun" => shared_sun,
      "limb_intervals" => limb?,
      "beam_intervals" => beam?,
      "idle_horizon_bounds" => Keyword.get(opts, :idle_horizon_bounds, limb?),
      "idle_battery_bounds" => idle?,
      "standby_bounds" => Keyword.get(controls, :standby_bounds, false),
      "park_minimum_dwell_s" =>
        get_in(study, ["attitude", "assets", hd(mission["assets"])["id"], "wait_policy", "park_minimum_dwell_s"]) || :null,
      "propagation_ms" => if(opts[:sparse] && workers > 1, do: :null, else: propagation),
      # Only the coordinator is traced. Use opportunity_generation_ms for parallel wall time.
      "discovery_probe_ms" => if(workers == 1, do: discovery, else: :null),
      "schedule_except_replay_ms" => scheduling,
      "final_resource_replay_ms" => replay,
      "elapsed_ms" => System.monotonic_time(:millisecond) - started
    })
  )
)
