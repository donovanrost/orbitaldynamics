defmodule Orbital.MissionReference.Attitude.Reference do
  @moduledoc "Earth/J2000/UTC convenience adapter for configurable attitude planning examples."
  alias Orbital.Foundation.{Epoch, Frame}
  alias Orbital.MissionAnalysis
  alias Orbital.MissionAnalysis.Admission
  alias Orbital.MissionReference.{AnchorSampler, ReferenceResolution}
  alias Orbital.Foundation.Arguments
  alias Orbital.MissionAnalysis.Attitude.Policy
  alias Orbital.MissionAnalysis.Models.Registry
  alias Orbital.MissionAnalysis.Native
  alias Orbital.MissionAnalysis.Support

  def run!(mission, study, opts \\ []), do: elem(run_profiled!(mission, study, opts), 0)

  @doc "Rebuild a full reference report's profile and bind its original geometry sources."
  def profile!(report, id) do
    alias Orbital.MissionAnalysis.Attitude.Plan
    study = report["attitude_study_configuration"]
    r = study["refinement"]

    opts = [
      tracking_lookback_s: r["tracking_lookback_s"],
      time_tolerance_s: r["time_tolerance_s"],
      max_extra_evaluations: r["max_extra_evaluations"]
    ]

    {:ok, run} =
      ReferenceResolution.prepare(
        report["baseline_configuration"],
        study["resolution_level"],
        opts,
        false,
        false,
        false,
        nil,
        anchor_step_s:
          report["integration_anchor_step_s"] || study["resolution_level"]["max_step_s"],
        selected_assets: MapSet.new([id])
      )

    asset =
      Enum.find(run.assets, &(&1.id == id)) |> Orbital.MissionAnalysis.Asset.Source.prepare!()

    profile = Plan.profile!(report, id, Frame.earth_inertial_j2000(), :utc)
    ids = MapSet.new(for %{kind: :law, key: key} <- profile.segments, do: key)

    sessions =
      for request <- run.requests, MapSet.member?(ids, request.id), into: %{} do
        {:ok, session, _} =
          request.model.prepare(request, asset.capabilities[request.model], run.context)

        {{id, request.id}, session}
      end

    {profile, Plan.sources(profile, asset, sessions, run.options[:window_refinement].state_at)}
  end

  @doc "Returns {report, timings}; timings are observations and never embedded in planning evidence."
  def run_profiled!(mission, study, opts \\ []) do
    case run_profiled(mission, study, opts) do
      {:ok, report, timings} -> {report, timings}
      {:error, {:admission_rejected, %Admission.Rejection{} = r}} -> raise r
      {:error, reason} -> raise ArgumentError, "attitude analysis failed: #{inspect(reason)}"
    end
  end

  @doc "Typed planner failures for review workflows; malformed reference inputs still raise."
  def run_profiled(mission, study, opts \\ []) do
    execute(mission, study, opts, nil)
  end

  @doc """
  Recompute the evidence of shared-demand summary rows, keyed by opportunity ID.
  Pass the original mission, study, admitted summary discovery options and
  the published `evidence_replay` provenance object. The
  report sink is ignored. Only the requested spacecraft are propagated. No
  scheduling is performed. A missing window or digest mismatch raises.
  """
  def window_evidence!(mission, study, opts, provenance, [_ | _] = summaries)
      when is_map(provenance) do
    unless is_struct(opts[:admission], Admission) and is_map(opts[:shared_demand]) and
             opts[:shared_demand][:mode] == nil and opts[:discovery_sink] == :summary,
           do: raise(ArgumentError, "replay requires admitted shared-demand summary discovery")

    opts =
      opts |> Keyword.delete(:report_sink) |> Keyword.put(:verification_sink, :compact_replay)

    case execute(mission, study, opts, %{provenance: provenance, rows: summaries}) do
      {:ok, windows, _} -> windows
      {:error, {:admission_rejected, error}} -> raise error
      {:error, why} -> raise ArgumentError, "evidence replay failed: #{inspect(why)}"
    end
  end

  defp replay_inputs(mission, study, opts) do
    controls = [
      anchor_step_s: study["resolution_level"]["max_step_s"],
      coarse_scan_s: nil,
      time_blocks: false,
      batch_scan: true,
      search_backend: :native,
      prepare_backend: :native,
      site_index: true,
      refined_screen: false,
      discovery_sink: nil,
      certified_interiors: false,
      service_unavailable_asset_ids: []
    ]

    options = Map.new(controls, fn {key, default} -> {key, Keyword.get(opts, key, default)} end)

    %{
      "mission_sha256" => Orbital.Artifact.Encoding.content_digest(mission),
      "study_sha256" => Orbital.MissionAnalysis.ReportStream.InputDigest.study(study),
      "options" => Orbital.MissionAnalysis.ReportData.encode(options),
      "admission" =>
        Orbital.MissionAnalysis.ReportData.encode(
          Map.take(opts[:admission], [:batch_work, :spool_bytes])
        )
    }
  end

  defp check_replay!(provenance, inputs) do
    for {key, value} <- inputs,
        provenance[key] !== value,
        do: raise(ArgumentError, "replay inputs differ: #{key}")
  end

  defp environment(context) do
    provenance =
      context.environment_config
      |> Orbital.Astro.Environment.SourceBoundProvider.provenance()
      |> Map.take(~w(content_sha256 dataset_semantic_sha256))

    if context.moon,
      do: Map.put(provenance, "moon_sha256", context.moon.source.identity),
      else: provenance
  end

  defp execute(mission, study, opts, replay) do
    if Keyword.keyword?(opts), do: Orbital.MissionAnalysis.ReportStream.validate_options!(opts)

    if Keyword.keyword?(opts) and not is_nil(opts[:admission]) do
      Admission.validate!(opts[:admission])

      if opts[:discovery_workers] || opts[:sparse_grid_budget],
        do: raise(ArgumentError, "choose one admission configuration")

      Admission.supported!(
        opts[:refined_screen] == true and opts[:include_samples] == false and
          not is_nil(opts[:discovery_sink]) and Keyword.get(opts, :site_index, true)
      )
    end

    if Keyword.keyword?(opts) and not is_nil(opts[:discovery_sink]) do
      Orbital.MissionReference.TrajectoryBlocks.with_store(fn directory, supervisor ->
        if opts[:admission] do
          registry = :ets.new(:prepared_spacecraft, [:set, :protected])

          try do
            Orbital.MissionAnalysis.SparseDiscovery.Worker.profile(fn ->
              plan(mission, study, opts, {:pipeline, directory, registry, supervisor}, replay)
            end)
          after
            :ets.delete(registry)
          end
        else
          plan(mission, study, opts, directory, replay)
        end
      end)
    else
      plan(mission, study, opts, nil, replay)
    end
  rescue
    error in Orbital.Astro.Trajectory.Provider.Error -> {:error, error.reason}
    error in Admission.Rejection -> {:error, {:admission_rejected, error}}
  end

  defp plan(source_mission, source_study, opts, directory, replay) do
    unless Keyword.keyword?(opts) and
             Keyword.keys(opts) --
               [
                 :catalog_snapshot,
                 :service_unavailable_asset_ids,
                 :include_samples,
                 :discovery_workers,
                 :discovery_nodes,
                 :discovery_sink,
                 :sparse_grid_budget,
                 :admission,
                 :shared_demand,
                 :anchor_step_s,
                 :time_blocks,
                 :coarse_scan_s,
                 :certified_interiors,
                 :search_backend,
                 :prepare_backend,
                 :verification_sink,
                 :report_sink,
                 :refined_screen,
                 :batch_scan,
                 :site_index,
                 :limb_intervals,
                 :path_kernel,
                 :moving_limb,
                 :moon,
                 :interval_checks,
                 :standby_bounds,
                 :idle_horizon_bounds,
                 :idle_battery_bounds
               ] == [] and
             length(Keyword.keys(opts)) == length(Enum.uniq(Keyword.keys(opts))),
           do: raise(ArgumentError, "invalid reference planner options")

    {mission, study, designs} =
      Orbital.MissionReference.Design.Study.expand!(source_mission, source_study, opts)

    models = Registry.models()
    mission = Orbital.MissionReference.ReferenceMission.resolve_sites!(mission)

    if opts[:admission] do
      Enum.each(mission["requests"], fn request ->
        unless Orbital.MissionAnalysis.PairScreen.module_for(%{model: models[request["model"]]}) ==
                 Orbital.MissionAnalysis.SampledScreen and
                 is_number(get_in(request, ["target", "altitude_km"])) do
          raise Admission.Rejection,
            budget: :unsupported_model,
            scope: {:request, request["id"]},
            required: 1,
            limit: 0,
            unit: :models,
            stage: :preflight,
            hint: "Use a model with a surface visibility screen and specify target height."
        end
      end)
    end

    workers =
      if opts[:admission],
        do: opts[:admission].workers,
        else: Keyword.get(opts, :discovery_workers, 1)

    include_samples = Keyword.get(opts, :include_samples, true)

    unless is_boolean(include_samples),
      do: raise(ArgumentError, "include_samples must be boolean")

    batch? = Keyword.get(opts, :batch_scan, true)
    unless is_boolean(batch?), do: raise(ArgumentError, "batch_scan must be boolean")

    screen = Keyword.get(opts, :refined_screen, false)

    unless is_boolean(screen) and
             (not screen or (not include_samples and is_map(study["opportunity_search"]))),
           do: raise(ArgumentError, "refined_screen requires compact refined opportunity search")

    site_index? = Keyword.get(opts, :site_index, screen)

    unless is_boolean(site_index?) and (not site_index? or screen),
      do: raise(ArgumentError, "site_index requires compact refined screening")

    if opts[:discovery_sink] != nil and not site_index?,
      do: raise(ArgumentError, "discovery_sink requires site_index")

    unless is_boolean(Keyword.get(opts, :time_blocks, false)) and
             (not Keyword.get(opts, :time_blocks, false) or opts[:discovery_sink] == :summary),
           do: raise(ArgumentError, "time_blocks requires summary discovery")

    if opts[:coarse_scan_s] && not site_index?,
      do: raise(ArgumentError, "coarse_scan_s requires indexed screening")

    native_discovery? =
      case Enum.uniq(Enum.map(mission["requests"], &models[&1["model"]])) do
        [model] ->
          adapter = Orbital.MissionAnalysis.Discovery.native(model)
          not is_nil(adapter) and adapter.available?()

        _ ->
          false
      end

    unless is_boolean(Keyword.get(opts, :certified_interiors, false)) and
             (!opts[:certified_interiors] or
                (opts[:discovery_sink] == :summary and is_integer(opts[:coarse_scan_s]) and
                   native_discovery?)),
           do:
             raise(
               ArgumentError,
               "certified_interiors requires native discovery, coarse screening and summary discovery"
             )

    backend = Keyword.get(opts, :search_backend, :native)
    unless backend in [:native, :reference], do: raise(ArgumentError, "invalid search_backend")
    limb? = Keyword.get(opts, :limb_intervals, false)

    unless is_boolean(limb?) and (not limb? or screen),
      do: raise(ArgumentError, "limb_intervals requires compact refined screening")

    kernel = Keyword.get(opts, :path_kernel)
    moving = Keyword.get(opts, :moving_limb, false)

    unless kernel in [nil, :reference, :native] and is_boolean(moving) and
             (limb? or (is_nil(kernel) and not moving)),
           do: raise(ArgumentError, "path acceleration requires compact limb screening")

    if kernel == :native and not Native.available?(),
      do: raise(ArgumentError, "native path kernel is not loaded")

    interval_checks =
      Enum.map(Keyword.get(opts, :interval_checks, []), &Registry.resolve!(Registry.checks(), &1))

    horizon? = Keyword.get(opts, :idle_horizon_bounds, limb?)

    unless is_boolean(horizon?) and (not horizon? or limb?),
      do: raise(ArgumentError, "idle_horizon_bounds requires compact reference interval bounds")

    idle? = Keyword.get(opts, :idle_battery_bounds, false)

    unless is_boolean(idle?) and (not idle? or limb?),
      do: raise(ArgumentError, "idle_battery_bounds requires compact reference interval bounds")

    standby? = Keyword.get(opts, :standby_bounds, idle?)

    unless is_boolean(standby?) and (not standby? or idle?),
      do: raise(ArgumentError, "standby_bounds requires idle_battery_bounds")

    unavailable = Keyword.get(opts, :service_unavailable_asset_ids, [])

    unless is_list(unavailable) and length(unavailable) <= 100 and
             Enum.all?(unavailable, &(&1 in Enum.map(mission["assets"], fn a -> a["id"] end))) and
             length(Enum.uniq(unavailable)) == length(unavailable),
           do: raise(ArgumentError, "service unavailability must name unique known asset IDs")

    unavailable = Enum.sort(unavailable)
    started = System.monotonic_time()

    Support.fields!(
      study,
      ~w(study_id mission_manifest resolution_level refinement attitude) ++
        Enum.filter(
          ~w(path_constraints horizon resources opportunity_search scheduling contact_plan state_quality_policy continuations rolling_horizon saved_motion),
          &Map.has_key?(study, &1)
        ),
      "attitude study"
    )

    Arguments.id!(study["study_id"])

    Orbital.MissionReference.PlanRevision.StateQuality.validate_policy!(
      study["state_quality_policy"],
      mission,
      study
    )

    Support.fields!(
      study["resolution_level"],
      ~w(sample_step_s max_step_s),
      "attitude resolution"
    )

    Support.fields!(
      study["refinement"],
      ~w(tracking_lookback_s time_tolerance_s max_extra_evaluations),
      "refinement"
    )

    r = study["refinement"]
    lookback = r["tracking_lookback_s"]

    certify =
      opts[:discovery_sink] == :summary and is_integer(opts[:coarse_scan_s]) and
        native_discovery? and is_number(lookback) and lookback >= 1 and
        trunc(lookback) == lookback

    opts = Keyword.put_new(opts, :certified_interiors, certify)

    declared =
      for %{"id" => id, "propagator" => %{"kind" => kind}} <- mission["assets"],
          kind != "j2",
          into: MapSet.new(),
          do: id

    if study["rolling_horizon"] && MapSet.size(declared) > 0,
      do: Orbital.Astro.Trajectory.Provider.reject!(:unsupported_horizon_provider)

    if replay do
      check_replay!(replay.provenance, replay_inputs(source_mission, source_study, opts))
      saved = Map.get(replay.provenance, "trajectory_providers", %{})

      if MapSet.new(Map.keys(saved)) != declared or
           replay.provenance["trajectory_identity_sha256"] !=
             trajectory_identity(source_mission, source_study, saved),
         do: raise(ArgumentError, "replay trajectory provider or row digest mismatch")
    end

    if Map.has_key?(mission, "scheduling"),
      do:
        raise(
          ArgumentError,
          "attitude planning takes scheduling from its planning study, not the mission manifest"
        )

    prepared =
      ReferenceResolution.prepare(
        mission,
        study["resolution_level"],
        [
          tracking_lookback_s: r["tracking_lookback_s"],
          time_tolerance_s: r["time_tolerance_s"],
          max_extra_evaluations: r["max_extra_evaluations"]
        ],
        screen,
        limb?,
        site_index?,
        directory,
        Keyword.take(opts, [
          :moon,
          :anchor_step_s,
          :coarse_scan_s,
          :search_backend,
          :prepare_backend,
          :certified_interiors,
          :time_blocks,
          :sparse_grid_budget,
          :admission
        ])
        |> Keyword.put(
          :selected_assets,
          replay && MapSet.new(replay.rows, &Map.fetch!(&1, "asset_id"))
        )
        |> Keyword.put(:discovery_workers, workers)
      )

    p =
      case prepared do
        {:ok, p} ->
          p

        {:error, reason} when not is_binary(reason) ->
          Orbital.Astro.Trajectory.Provider.reject!(reason)

        other ->
          raise MatchError, term: other
      end

    if replay, do: check_replay!(replay.provenance, %{"environment" => environment(p.context)})
    mission = Map.merge(mission, p.resolved_orbits)

    {requests, joins} =
      Orbital.MissionReference.PlanRevision.Continuation.attach!(
        mission,
        study,
        p.requests
      )

    p = %{p | requests: requests}

    available_assets =
      Enum.map(p.assets, fn asset ->
        if asset.id in unavailable, do: %{asset | capabilities: %{}}, else: asset
      end)

    config = study["attitude"]

    Support.fields!(
      config,
      ~w(assets profile_step_s derivative_step_s search_step_s max_candidate_starts max_evaluations),
      "attitude options"
    )

    assets =
      Map.new(config["assets"], fn {id, a} ->
        Support.fields!(
          a,
          ~w(max_rate_deg_s max_accel_deg_s2 settling_s initial pointing_configurations) ++
            Map.keys(
              Map.take(a, ~w(rigid_body wheel_timing_resource_id wait_policy keep_out_detours))
            ),
          "asset attitude"
        )

        initial =
          case a["initial"] do
            :null ->
              :unknown

            i ->
              Support.fields!(
                i,
                ~w(epoch_s time_scale frame quaternion_wxyz angular_velocity_inertial_deg_s),
                "initial attitude"
              )

              unless i["time_scale"] == "utc" and i["frame"] == "eci_j2000",
                do:
                  raise(
                    ArgumentError,
                    "reference attitude requires explicit Earth/J2000/UTC initial state"
                  )

              %{
                epoch: Epoch.new!(i["epoch_s"], :utc),
                frame: Frame.earth_inertial_j2000(),
                quaternion: i["quaternion_wxyz"],
                angular_velocity_deg_s: i["angular_velocity_inertial_deg_s"]
              }
          end

        configs =
          Map.new(a["pointing_configurations"], fn {name, c} ->
            {Registry.resolve!(models, name), c}
          end)

        value = %{
          max_rate_deg_s: a["max_rate_deg_s"],
          max_accel_deg_s2: a["max_accel_deg_s2"],
          settling_s: a["settling_s"],
          initial: initial,
          pointing_configurations: configs
        }

        value =
          if Map.has_key?(a, "keep_out_detours"),
            do: Map.put(value, :keep_out_detours, a["keep_out_detours"]),
            else: value

        value =
          if Map.has_key?(a, "wait_policy"),
            do: Map.put(value, :wait_policy, a["wait_policy"]),
            else: value

        value =
          if get_in(study, ["saved_motion", "assets", id]),
            do: Map.put(value, :saved_motion, get_in(study, ["saved_motion", "assets", id])),
            else: value

        value =
          if Map.has_key?(a, "wheel_timing_resource_id"),
            do: Map.put(value, :wheel_timing_resource_id, a["wheel_timing_resource_id"]),
            else: value

        value = if joins[id], do: Map.put(value, :continuation_request_id, joins[id]), else: value

        value =
          if Map.has_key?(a, "rigid_body") do
            c = a["rigid_body"]

            unless is_map(c),
              do: raise(ArgumentError, "rigid body must be an explicit configuration object")

            Support.fields!(
              c,
              ~w(inertia_tensor_kg_m2 max_body_torque_nm),
              "rigid body"
            )

            Map.put(value, :rigid_body, %{
              inertia_tensor_kg_m2: c["inertia_tensor_kg_m2"],
              max_body_torque_nm: c["max_body_torque_nm"]
            })
          else
            value
          end

        {id, value}
      end)

    compact = opts[:verification_sink] == :compact_replay

    policy =
      Policy.new!(assets,
        profile_step_s: config["profile_step_s"],
        derivative_step_s: config["derivative_step_s"],
        search_step_s: config["search_step_s"],
        max_candidate_starts: config["max_candidate_starts"],
        max_evaluations: config["max_evaluations"],
        resources:
          if(Map.has_key?(study, "resources"),
            do: Orbital.MissionReference.Resource.Reference.policy!(study["resources"], compact),
            else: nil
          ),
        horizon: horizon!(study["horizon"]),
        path_constraints:
          if(Map.has_key?(study, "path_constraints"),
            do:
              Orbital.MissionReference.Path.Reference.policy!(study["path_constraints"], compact),
            else: nil
          )
      )

    preparation_ms =
      System.convert_time_unit(System.monotonic_time() - started, :native, :microsecond) / 1000

    options =
      p.options
      |> Keyword.update!(
        :window_refinement,
        &%{
          &1
          | route_worker: fn run -> AnchorSampler.with_state_cache(run) end,
            interval_checks: interval_checks,
            path_batch:
              if(kernel, do: {Orbital.MissionReference.ReferenceResolution.Hold, kernel}),
            moving_limb: moving,
            standby_bounds: standby?,
            idle_horizon_bounds: horizon?,
            idle_battery_bounds: idle?,
            batch_scan: batch?,
            search_backend: backend,
            summarize_empty_intervals:
              opts[:discovery_sink] == :summary and is_integer(opts[:coarse_scan_s]),
            time_blocks:
              opts[:discovery_sink] == :summary and Keyword.get(opts, :time_blocks, false)
        }
      )
      |> Keyword.put(:shared_demand, opts[:shared_demand])
      |> Keyword.put(:contact_plan, study["contact_plan"])
      |> Keyword.put(:report_sink, opts[:report_sink])
      |> Keyword.put(:verification_sink, opts[:verification_sink])
      |> Keyword.put(:admission, opts[:admission])
      |> Keyword.put(:sparse_grid_budget, opts[:sparse_grid_budget])
      |> Keyword.put(:discovery_sink, opts[:discovery_sink])
      |> Keyword.put(:include_samples, include_samples)
      |> Keyword.put(:discovery_nodes, Keyword.get(opts, :discovery_nodes, [node()]))
      |> Keyword.merge(if opts[:admission], do: [], else: [discovery_workers: workers])
      |> Keyword.put(:attitude, policy)
      |> opportunity_options(study)
      |> scheduling_options(study)

    finalize = fn
      %{"format" => "verified_fleet_summary.v1"} = report ->
        metadata = trajectory_metadata(p, declared, source_mission, source_study)
        report = Map.merge(report, metadata)

        if mission["constellation"],
          do: Map.put(report, "constellation", mission["constellation"]),
          else: report

      report ->
        report =
          Map.merge(report, %{
            "attitude_study_configuration" => source_study,
            "baseline_configuration" => source_mission
          })
          |> Orbital.MissionAnalysis.Resource.SolarDiagnostics.annotate()

        report =
          if mission["constellation"],
            do: Map.put(report, "constellation", mission["constellation"]),
            else: report

        metadata = trajectory_metadata(p, declared, source_mission, source_study)
        report = Map.merge(report, metadata)
        report = if designs, do: Map.put(report, "design_provenance", designs), else: report

        report =
          if report["evidence_digest"] && opts[:admission] do
            {:pipeline, _, registry, _} = directory

            provenance =
              Map.merge(replay_inputs(source_mission, source_study, opts), %{
                "environment" => environment(p.context),
                "architecture" => to_string(:erlang.system_info(:system_architecture)),
                "native_prepared_assets" => :ets.lookup_element(registry, :native_count, 2, 0),
                "native_batch_results" => report["sparse_discovery"]["native_batch_results"]
              })

            Map.put(report, "evidence_replay", Map.merge(provenance, metadata))
          else
            report
          end

        coverage =
          if study["rolling_horizon"] do
            prepared = Enum.map(p.assets, &Orbital.MissionAnalysis.Asset.Source.fetch!/1)

            Orbital.MissionReference.PlanRevision.HorizonExtension.capture(mission, study, %{
              p
              | assets: prepared
            })
          end

        report = if coverage, do: Map.put(report, "trajectory_coverage", coverage), else: report

        if unavailable == [],
          do: report,
          else:
            Map.put(report, "service_unavailability", %{
              "asset_ids" => unavailable,
              "scope" => "all_service_opportunities_in_this_analysis",
              "assumption" =>
                "trajectory, attitude, idle/terminal paths and resources remain modeled"
            })
    end

    with {:ok, report, times} <-
           AnchorSampler.with_state_cache(fn ->
             if replay do
               MissionAnalysis.replay_windows(
                 available_assets,
                 p.requests,
                 p.context,
                 options,
                 replay.rows
               )
             else
               MissionAnalysis.run_profiled(
                 available_assets,
                 p.requests,
                 p.context,
                 options,
                 finalize
               )
             end
           end) do
      if replay do
        actual = provider_evidence(p.assets, declared)

        expected =
          Map.take(
            Map.get(replay.provenance, "trajectory_providers", %{}),
            Enum.map(p.assets, & &1.id)
          )

        if actual !== expected,
          do: raise(ArgumentError, "replay trajectory provider or row digest mismatch")
      end

      times =
        if opts[:admission], do: Map.put(times, "spool_bytes", p.spool_bytes.()), else: times

      {:ok, report, Map.put(times, "preparation_ms", preparation_ms)}
    end
  end

  defp provider_evidence(assets, declared) do
    if MapSet.size(declared) == 0 do
      %{}
    else
      for asset <- assets, MapSet.member?(declared, asset.id), into: %{} do
        prepared = Orbital.MissionAnalysis.Asset.Source.fetch!(asset)
        {asset.id, Map.fetch!(prepared.trajectory.assumptions, "trajectory_provider")}
      end
    end
  end

  defp trajectory_metadata(prepared, declared, mission, study) do
    providers = provider_evidence(prepared.assets, declared)

    if map_size(providers) == 0 do
      if study["contact_plan"],
        do: %{"integration_anchor_step_s" => prepared.anchor_step_s},
        else: %{}
    else
      %{
        "integration_anchor_step_s" => prepared.anchor_step_s,
        "trajectory_providers" => providers,
        "trajectory_identity_sha256" => trajectory_identity(mission, study, providers)
      }
    end
  end

  defp trajectory_identity(_, _, providers) when map_size(providers) == 0, do: nil

  defp trajectory_identity(mission, study, providers) do
    Orbital.Artifact.Encoding.content_digest(%{
      "mission_sha256" => Orbital.Artifact.Encoding.content_digest(mission),
      "study_sha256" => Orbital.MissionAnalysis.ReportStream.InputDigest.study(study),
      "trajectory_providers" => providers
    })
  end

  defp scheduling_options(options, %{"scheduling" => config}),
    do:
      Keyword.put(
        options,
        :scheduling,
        Orbital.MissionReference.Scheduling.Reference.policy!(config)
      )

  defp scheduling_options(options, _), do: options

  defp opportunity_options(options, %{"opportunity_search" => config}) do
    keys =
      ~w(max_check_step_s time_tolerance_s max_iterations max_evaluations entry_margin_s exit_margin_s)a

    Support.fields!(config, Enum.map(keys, &Atom.to_string/1), "opportunity search")

    policy =
      Orbital.MissionAnalysis.Opportunity.Policy.new!(
        Enum.map(keys, fn key -> {key, Map.fetch!(config, Atom.to_string(key))} end)
      )

    Keyword.put(options, :opportunity_search, policy)
  end

  defp opportunity_options(options, _), do: options

  defp horizon!(nil), do: nil

  defp horizon!(h) do
    Support.fields!(h, ~w(starts_at_s ends_at_s time_scale terminals), "horizon")
    unless h["time_scale"] == "utc", do: raise(ArgumentError, "reference horizon requires UTC")

    terminals =
      Map.new(h["terminals"], fn {id, t} ->
        value =
          case t do
            :null ->
              :unknown

            _ ->
              Support.fields!(
                t,
                ~w(strategy frame quaternion_wxyz mode) ++
                  Map.keys(Map.take(t, ["pose_derivation"])) ++
                  if(t["strategy"] in ["activity_boundary", "execution_boundary"],
                    do: ["angular_velocity_inertial_deg_s"],
                    else: []
                  ),
                "terminal"
              )

              unless t["strategy"] in [
                       "fixed_inertial",
                       "activity_boundary",
                       "execution_boundary"
                     ] and
                       t["frame"] == "eci_j2000",
                     do:
                       raise(
                         ArgumentError,
                         "reference terminal requires fixed_inertial in eci_j2000"
                       )

              value = %{
                frame: Frame.earth_inertial_j2000(),
                quaternion: t["quaternion_wxyz"],
                mode: if(t["mode"] == :null, do: :unknown, else: t["mode"])
              }

              value =
                if Map.has_key?(t, "pose_derivation"),
                  do: Map.put(value, :pose_derivation, t["pose_derivation"]),
                  else: value

              if t["strategy"] in ["activity_boundary", "execution_boundary"],
                do:
                  Map.merge(value, %{
                    boundary: true,
                    angular_velocity_deg_s: t["angular_velocity_inertial_deg_s"]
                  }),
                else: value
          end

        {id, value}
      end)

    %{
      start: Epoch.new!(h["starts_at_s"], :utc),
      stop: Epoch.new!(h["ends_at_s"], :utc),
      terminals: terminals
    }
  end
end
