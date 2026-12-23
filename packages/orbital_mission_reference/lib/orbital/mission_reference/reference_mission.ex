defmodule Orbital.MissionReference.ReferenceMission do
  @moduledoc """
  Earth mission scenarios with per-spacecraft trajectory providers built on the generic MissionAnalysis API.

  This convenience adapter deliberately accepts named surface models and fixed-attitude tasks
  and the checked-in finite Earth environment. Other bodies and
  models use the core API directly. It is not a flight mission definition format.
  """
  alias Orbital.Astro.Trajectory.Rows
  alias Orbital.Astro.Trajectory.Provider, as: TrajectoryProvider

  alias Orbital.{
    Foundation.CentralBody,
    Foundation.Epoch,
    Foundation.Frame,
    Foundation.OrbitElements,
    Astro.Scenario,
    Foundation.Spacecraft,
    Foundation.SurfaceSite
  }

  alias Orbital.Astro.Environment.SourceBoundProvider, as: Provider
  alias Orbital.MissionAnalysis
  alias Orbital.{MissionAnalysis.Asset, Astro.OrbitDesign, MissionAnalysis.Request}
  alias Orbital.Foundation.Arguments
  alias Orbital.Astro.SphericalScene
  alias Orbital.Astro.Environment.CachedEnvironment
  alias Orbital.MissionAnalysis.Models.Registry
  alias Orbital.MissionAnalysis.Support
  alias Orbital.Astro.Propagators.J2
  alias Orbital.MissionReference.TrajectoryBlocks
  alias TrajectoryBlocks.Preparation

  def load!(path) do
    bytes = File.read!(path)
    if byte_size(bytes) > 16_000_000, do: raise(ArgumentError, "manifest exceeds 16 MB")

    decoders = %{
      object_start: fn _ -> %{} end,
      object_push: fn key, value, object ->
        if Map.has_key?(object, key), do: raise(ArgumentError, "duplicate JSON key: #{key}")
        Map.put(object, key, value)
      end,
      object_finish: fn object, old -> {object, old} end
    }

    case :json.decode(bytes, :root, decoders) do
      {%{} = config, :root, <<>>} -> config
      _ -> raise ArgumentError, "expected one JSON object"
    end
  end

  def run!(config, opts \\ []) do
    opts =
      Keyword.validate!(opts, [
        :include_samples,
        :discovery_workers,
        :discovery_nodes,
        :screen_pairs
      ])

    prepared = prepare!(config)

    case MissionAnalysis.run(
           prepared.assets,
           prepared.requests,
           prepared.context,
           Keyword.merge(prepared.options, opts)
         ) do
      {:ok, report} -> Map.put(report, "reference_mission", prepared.metadata)
      {:error, reason} -> raise ArgumentError, "mission analysis failed: #{inspect(reason)}"
    end
  end

  @doc "Builds explicit core inputs, also available to independent baseline comparisons."
  def prepare!(config), do: prepare(config, :all_pairs)

  @doc false
  def prepare_anchors!(config), do: prepare(config, :anchors)

  def prepare_anchors!(config, directory, checkpoints? \\ false, workers \\ 1),
    do: prepare(config, :anchors, directory, checkpoints?, workers)

  def prepare_anchors!(
        config,
        directory,
        checkpoints?,
        workers,
        budget,
        backend \\ :native,
        selected \\ nil
      ),
      do: prepare(config, :anchors, directory, checkpoints?, workers, budget, backend, selected)

  @doc "Resolves manifest site references to the target used by the numerical models."
  def resolve_sites!(%{"sites" => sites} = config) when is_list(sites) do
    bounded_list!(sites, 0xFFFF_FFFF, "sites", 0)

    table =
      Map.new(sites, fn site ->
        fields!(site, ~w(id latitude_deg longitude_deg altitude_km minimum_elevation_deg))
        id = Arguments.id!(site["id"])

        SurfaceSite.new!(id, site["latitude_deg"], site["longitude_deg"],
          altitude_km: site["altitude_km"],
          minimum_elevation_deg: site["minimum_elevation_deg"]
        )

        {id, site}
      end)

    if map_size(table) != length(sites), do: raise(ArgumentError, "duplicate site id")

    {requests, _definitions} =
      Enum.map_reduce(config["requests"], table, fn request, definitions ->
        case request do
          %{"site_id" => id} ->
            site = table[id] || raise ArgumentError, "unknown site #{inspect(id)}"

            if Map.has_key?(request, "target"),
              do: raise(ArgumentError, "choose site_id or target")

            {request |> Map.delete("site_id") |> Map.put("target", site), definitions}

          %{"target" => %{"id" => id} = target} ->
            if Map.has_key?(definitions, id) and definitions[id] != target,
              do: raise(ArgumentError, "conflicting inline target #{id}")

            {request, Map.put(definitions, id, target)}

          _ ->
            {request, definitions}
        end
      end)

    config |> Map.delete("sites") |> Map.put("requests", requests)
  end

  def resolve_sites!(config), do: config

  defp prepare(
         config,
         admission,
         directory \\ nil,
         checkpoints? \\ false,
         workers \\ 1,
         budget \\ nil,
         backend \\ :native,
         selected \\ nil
       ) do
    config =
      config |> resolve_sites!() |> Orbital.MissionReference.Design.Constellation.resolve!()

    unless is_integer(workers) and workers in 1..64,
      do: raise(ArgumentError, "discovery_workers must be in 1..64")

    fields!(
      config,
      ~w(mission_id epoch_s duration_s sample_step_s max_step_s solar_year_s max_sample_gap_s asset_separation_s assets requests) ++
        Enum.filter(~w(scheduling constellation demand_distribution), &Map.has_key?(config, &1))
    )

    id = Arguments.id!(config["mission_id"])
    duration = Arguments.number!(config["duration_s"], "duration_s", 1, 86_400)
    step = Arguments.number!(config["sample_step_s"], "sample_step_s", 1, duration)
    max_step = Arguments.number!(config["max_step_s"], "max_step_s", 0.1, step)

    if directory == nil and duration / step > 9999,
      do: raise(ArgumentError, "too many trajectory samples")

    bounded_list!(config["assets"], 6000, "assets")
    request_limit = if budget, do: 0xFFFF_FFFF, else: legacy_request_limit(admission, directory)
    bounded_list!(config["requests"], request_limit, "requests", 0)
    # The refined screen charges surviving pairs after building the anchor mesh.
    multiplier = if admission == :anchors, do: 1, else: max(length(config["requests"]), 1)

    # Dense blocks are cheaper to read. Reserve seed-only replay for fleets
    # whose full anchor stream would actually exceed the durable store budget.
    count = Rows.count(duration, step)

    external_count =
      Enum.count(config["assets"], fn asset ->
        Map.get(asset, "propagator", %{"kind" => "j2"}) != %{"kind" => "j2"}
      end)

    fleet_samples = length(config["assets"]) * count

    checkpoints? =
      case checkpoints? do
        :bounded when not is_nil(budget) ->
          trunc(step) == step and trunc(max_step) == max_step and
            fleet_samples * Rows.row_bytes() > budget.spool_bytes

        :bounded ->
          fleet_samples > 3_000_000

        flag when is_boolean(flag) ->
          flag
      end

    # Replaying a block from its seed must reproduce the original integration grid.
    if checkpoints? and (trunc(step) != step or trunc(max_step) != max_step),
      do: raise(ArgumentError, "checkpoint replay requires integer-second anchor and RK4 steps")

    anchor_count =
      external_count * count +
        (length(config["assets"]) - external_count) *
          TrajectoryBlocks.stored_anchors(count, checkpoints?)

    if is_nil(budget) and directory != nil and anchor_count > 3_000_000,
      do:
        raise(
          ArgumentError,
          "streamed mission requires #{anchor_count} trajectory anchors; store budget is 3000000"
        )

    if is_nil(budget) and not checkpoints? and length(config["assets"]) > 100 and
         length(config["assets"]) * (ceil(duration / step) + 1) *
           multiplier > 3_000_000,
       do:
         raise(ArgumentError, "large fleet exceeds 3000000 trajectory sample/request evaluations")

    epoch = Epoch.new!(Arguments.number!(config["epoch_s"], "epoch_s", -1.0e12, 1.0e12), :utc)
    body = CentralBody.earth()
    frame = Frame.earth_inertial_j2000()
    {:ok, dataset} = Provider.load(Provider.checked_in_options())
    {:ok, environment} = CachedEnvironment.at(epoch, dataset)
    # Check the full propagation interval, not just each eventual opportunity.
    {:ok, _} = CachedEnvironment.at(Epoch.add(epoch, duration), dataset)
    scene = SphericalScene.new!(body, frame, :utc, {CachedEnvironment, dataset})

    solar_year = config["solar_year_s"]

    spool = if budget, do: {:atomics.new(1, []), budget.spool_bytes}

    mesh = Preparation.new(directory, backend, body, duration, step, max_step)

    # Resolve the entire constellation and choose checkpoint layout at the
    # original fleet size before limiting propagation to requested members.
    specs =
      if selected,
        do: Enum.filter(config["assets"], &MapSet.member?(selected, &1["id"])),
        else: config["assets"]

    if selected && length(specs) != MapSet.size(selected),
      do: raise(ArgumentError, "unknown replay asset")

    models = Registry.models()

    jobs =
      Enum.map(specs, fn spec ->
        {recipe, spec} = Map.pop(spec, "propagator", %{"kind" => "j2"})
        provider = TrajectoryProvider.resolve!(recipe)

        spacecraft =
          Spacecraft.new!(spec["id"], Arguments.positive!(spec["dry_mass_kg"], "dry_mass_kg"))

        {scenario, inclination, raan} =
          if provider == :j2 or provider.initial_state?() do
            {body, frame} =
              if recipe["origin"] == "moon" do
                unless Map.has_key?(spec, "initial_state"),
                  do: TrajectoryProvider.reject!(:missing_lunar_initial_state)

                {CentralBody.moon(), Frame.moon_eme2000()}
              else
                {body, frame}
              end

            {state, inclination, raan} =
              initial_orbit!(spec, body, epoch, frame, solar_year, environment)

            scenario =
              Scenario.new!(spec["id"], spacecraft, state,
                duration_s: duration,
                output_step_s: step,
                central_body: body
              )

            {scenario, inclination, raan}
          else
            fields!(spec, ~w(id dry_mass_kg payloads resource_budgets))
            {nil, nil, nil}
          end

        unless is_map(spec["payloads"]) and map_size(spec["payloads"]) > 0,
          do: raise(ArgumentError, "payloads must be a nonempty object")

        capabilities =
          Map.new(spec["payloads"], fn {name, payload} ->
            model = Registry.resolve!(models, name)
            if function_exported?(model, :payload!, 1), do: model.payload!(payload)
            {model, payload}
          end)

        if map_size(capabilities) != map_size(spec["payloads"]),
          do: raise(ArgumentError, "duplicate payload model on asset #{spec["id"]}")

        %{
          id: spacecraft.id,
          scenario: scenario,
          provider: provider,
          source:
            if(provider != :j2,
              do:
                {recipe,
                 %{
                   scenario: scenario,
                   epoch: epoch,
                   duration: duration,
                   step: step,
                   environment: dataset
                 }}
            ),
          capabilities: capabilities,
          budgets: spec["resource_budgets"],
          orbit:
            if scenario do
              %{"asset_id" => spacecraft.id, "inclination_deg" => inclination, "raan_deg" => raan}
            else
              %{"asset_id" => spacecraft.id, "source" => recipe["kind"]}
            end
        }
      end)

    __MODULE__.ServiceProfile.validate_bindings!(config)
    shell = __MODULE__.Coverage.validate!(config)

    finish = fn job, rows ->
      {trajectory, table} =
        cond do
          job.provider != :j2 ->
            {recipe, ctx} = job.source
            source = TrajectoryProvider.prepare!(job.provider, recipe, ctx)

            TrajectoryBlocks.store!(
              spool_directory(directory),
              job.id,
              source,
              spool
            )

          directory ->
            TrajectoryBlocks.propagate!(
              spool_directory(directory),
              job.scenario,
              max_step,
              checkpoints?,
              spool,
              rows
            )

          true ->
            {propagate_reference!(job.scenario, max_step), nil}
        end

      if shell do
        states = if table, do: TrajectoryBlocks.states(table), else: trajectory.states

        if Enum.any?(states, &(Orbital.Foundation.Vector3.norm(&1.position_km) > shell)),
          do: raise(ArgumentError, "trajectory outside coverage shell")
      end

      asset = Asset.new!(job.id, trajectory, job.capabilities, job.budgets)
      {asset, job.orbit, table}
    end

    pairs =
      case directory do
        {:pipeline, _, registry, supervisor} ->
          producer = Preparation.start(supervisor, jobs, mesh)

          Enum.map(jobs, fn job ->
            id = job.id

            source = %Orbital.MissionAnalysis.Asset.Source{
              id: id,
              capabilities: job.capabilities,
              resource_budgets: job.budgets,
              first_epoch: epoch,
              last_epoch: Epoch.add(epoch, duration),
              prepare: fn ->
                # Keep allocations and file IO off the coordinator's fleet-sized heap.
                {{asset, _, table}, rows} =
                  TrajectoryBlocks.prepare!(supervisor, fn ->
                    rows = if job.provider == :j2, do: Preparation.take(producer, id)
                    {finish.(job, rows), rows}
                  end)

                true = :ets.insert_new(registry, {id, asset, table})

                # Projection of the new slot runs synchronously before the next
                # preparation. Keep only this member's full rows for discovery.
                if rows do
                  :ets.update_counter(registry, :native_count, {2, 1}, {:native_count, 0})
                  dense = %{table | path: {:packed, make_ref(), rows}, replay: nil}
                  :ets.insert(registry, {:latest, id, dense})
                end
              end,
              fetch: fn -> :ets.lookup_element(registry, id, 2) end
            }

            table = fn ->
              # Match inside ETS. Fetching an unrelated packed trajectory
              # adds its binary to the reader's virtual heap on every miss.
              case :ets.select(registry, [{{:latest, id, :"$1"}, [], [:"$1"]}]) do
                [dense] -> dense
                [] -> :ets.lookup_element(registry, id, 3)
              end
            end

            {source, job.orbit, table}
          end)

        _ ->
          Preparation.eager(jobs, mesh, workers, finish)
      end

    requests = Enum.map(config["requests"], &request!(&1, models))

    %{
      assets: Enum.map(pairs, &elem(&1, 0)),
      requests: requests,
      context: scene,
      options:
        [
          max_sample_gap_s: config["max_sample_gap_s"],
          asset_separation_s: config["asset_separation_s"]
        ] ++ scheduling_option(config),
      metadata: %{
        "mission_id" => id,
        "configuration" => config,
        "orbit_estimates" => Enum.map(pairs, &elem(&1, 1)),
        "limits" => trajectory_limits(config, external_count)
      }
    }
    |> then(fn p ->
      cond do
        match?({:pipeline, _, _, _}, directory) ->
          Map.put(p, :spool_bytes, fn -> :atomics.get(elem(spool, 0), 1) end)

        spool ->
          Map.put(p, :spool_bytes, :atomics.get(elem(spool, 0), 1))

        true ->
          p
      end
    end)
    |> then(fn p ->
      if directory || external_count > 0,
        do:
          Map.put(
            p,
            :anchor_tables,
            for({a, _, table} <- pairs, table != nil, into: %{}, do: {a.id, table})
          ),
        else: p
    end)
  end

  defp initial_orbit!(%{"initial_state" => cart} = spec, body, epoch, frame, _, _) do
    fields!(spec, ~w(id initial_state dry_mass_kg payloads resource_budgets))
    fields!(cart, ~w(position_km velocity_km_s))

    state =
      Orbital.Foundation.StateVector.new!(
        Arguments.vector!(cart["position_km"], "position_km"),
        Arguments.vector!(cart["velocity_km_s"], "velocity_km_s"),
        epoch,
        frame
      )

    elements = OrbitElements.from_state!(state, body)
    {state, elements.inclination_deg, elements.raan_deg}
  end

  defp initial_orbit!(spec, body, epoch, frame, solar_year, environment) do
    fields!(
      spec,
      ~w(id altitude_km local_time_ascending_node_h initial_argument_of_latitude_deg dry_mass_kg payloads resource_budgets)
    )

    altitude = Arguments.number!(spec["altitude_km"], "altitude_km", 150, 2000)

    inclination =
      OrbitDesign.sun_synchronous_inclination_deg!(body, altitude, solar_year)

    raan =
      OrbitDesign.raan_deg!(environment.sun_direction, spec["local_time_ascending_node_h"])

    phase =
      Arguments.number!(
        spec["initial_argument_of_latitude_deg"],
        "initial_argument_of_latitude_deg",
        0,
        360
      )

    state =
      OrbitElements.to_state!(
        %{
          semi_major_axis_km: body.equatorial_radius_km + altitude,
          eccentricity: 0.0,
          inclination_deg: inclination,
          raan_deg: raan,
          argument_of_latitude_deg: phase
        },
        body,
        epoch: epoch,
        frame: frame
      )

    {state, inclination, raan}
  end

  defp legacy_request_limit(:anchors, directory) when is_binary(directory), do: 2000
  defp legacy_request_limit(_, _), do: 100

  defp trajectory_limits(config, external_count) do
    assets = config["assets"]
    zonal? = external_count < length(assets)
    elements? = Enum.any?(assets, &Map.has_key?(&1, "altitude_km"))

    limits =
      if(config["constellation"],
        do: [
          "Earth circular orbit reference adapter, not company spacecraft specifications",
          "Calibrated J2 shell seeds resolved to osculating J2000 Cartesian states at the mission epoch",
          "J2-only propagation about J2000 z; no drag, maneuvers, orbit determination uncertainty, or station keeping"
        ],
        else: [
          "Earth circular orbit reference adapter, not company spacecraft specifications",
          "first-order mean J2 sun-synchronous inclination initialized as osculating elements; no exact repeat guarantee",
          "ascending-node local solar time estimated from initial Sun right ascension; not a mean-Sun ephemeris",
          "J2-only propagation; no drag, maneuvers, orbit determination uncertainty, or station keeping"
        ]
      )

    if external_count == 0 do
      limits
    else
      orbit_limits =
        cond do
          zonal? -> limits
          elements? -> Enum.drop(limits, -1)
          true -> []
        end

      gp_limits =
        if Enum.any?(assets, &(get_in(&1, ~w(propagator kind)) == "sgp4")),
          do: [
            "SGP4 residuals measure agreement with the model. GP prediction errors against the physical orbit can reach kilometres."
          ],
          else: []

      orbit_limits ++
        [
          "Earth J2000 UTC trajectories with per-asset propagation and sampled interpolation checks"
        ] ++ gp_limits
    end
  end

  defp propagate_reference!(scenario, max_step) do
    {:ok, trajectory} = J2.propagate(scenario, max_step_s: max_step)
    trajectory
  end

  # Optional scheduling policy (strategy, availability, command delivery...) for sampled plans.
  defp scheduling_option(%{"scheduling" => s}),
    do: [scheduling: Orbital.MissionReference.Scheduling.Reference.policy!(s)]

  defp scheduling_option(_), do: []

  @doc "Parse one trusted reference request, also used to preserve original sessions for activity segments."
  def request!(spec), do: request!(spec, Registry.models())

  defp request!(spec, models) do
    fields!(
      spec,
      ~w(id model activity_type target starts_at_s ends_at_s duration_s value parameters resource_costs)
    )

    subject =
      if spec["model"] == "fixed_attitude" do
        unless spec["target"] == :null,
          do: raise(ArgumentError, "fixed attitude requires null target")

        nil
      else
        target = spec["target"]
        fields!(target, ~w(id latitude_deg longitude_deg altitude_km minimum_elevation_deg))

        SurfaceSite.new!(target["id"], target["latitude_deg"], target["longitude_deg"],
          altitude_km: target["altitude_km"],
          minimum_elevation_deg: target["minimum_elevation_deg"]
        )
      end

    Request.new!(spec["id"], Registry.resolve!(models, spec["model"]), subject,
      activity_type: spec["activity_type"],
      starts_at_s: spec["starts_at_s"],
      ends_at_s: spec["ends_at_s"],
      duration_s: spec["duration_s"],
      time_scale: :utc,
      value: spec["value"],
      parameters: spec["parameters"],
      resource_costs: spec["resource_costs"]
    )
  end

  defp fields!(map, keys), do: Support.fields!(map, keys, "reference configuration")

  defp spool_directory({:pipeline, path, _, _}), do: path
  defp spool_directory(path), do: path

  defp bounded_list!(list, limit, name, minimum \\ 1) do
    unless is_list(list) and length(list) in minimum..limit,
      do: raise(ArgumentError, "#{name} must contain #{minimum}..#{limit} entries")
  end
end
