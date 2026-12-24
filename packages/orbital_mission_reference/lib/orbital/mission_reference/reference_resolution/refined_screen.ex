defmodule Orbital.MissionReference.ReferenceResolution.RefinedScreen do
  @moduledoc """
  The reference `Screening` for sampled Earth missions over a source-bound environment.

  Builds one anchor sampler plus conservative block bounds from the original integration
  anchors, then uses them to exclude surface requests whose horizon the spacecraft
  provably never clears, to prove path intervals, and to certify
  idle battery reserves. Set as `screening` on the `WindowRefinement` by
  `ReferenceResolution`.
  """
  @behaviour Orbital.MissionAnalysis.Screening
  alias Orbital.Foundation.{CentralBody, Frame, Vector3}
  alias Orbital.MissionReference.{AnchorSampler, TrajectoryBlocks}
  alias Orbital.{MissionAnalysis.Path.Check, MissionReference.ReferenceResolution.LimbIntervals}
  alias Orbital.MissionReference.ReferenceResolution
  alias Orbital.MissionAnalysis.Discovery
  alias Discovery.{Blocks, SiteIndex}
  alias Orbital.MissionReference.ReferenceResolution.IdleBattery

  alias Orbital.Astro.SphericalScene
  alias Orbital.MissionAnalysis.{PairScreen, SampledScreen}
  alias Orbital.Astro.Environment.{CachedEnvironment, Provider}

  # Construct both callbacks from the same immutable anchors. Comparing the
  # actual sampler and scene also prevents reusing bounds after replacing either.
  def build!(assets, step, scene) do
    {sample, lookup, _} = build!(assets, step, scene, false)
    {sample, lookup}
  end

  def build!(assets, step, scene, limb?) do
    {sampler, screen, path_state, _subset} = projectable!(assets, step, scene, limb?)
    {sampler, screen, path_state}
  end

  def projectable!(
        assets,
        step,
        %SphericalScene{environment_provider: CachedEnvironment} = scene,
        limb?,
        requests \\ [],
        tables \\ %{},
        coarse_s \\ nil,
        bounds_mode \\ false,
        interior_lookback \\ nil,
        backend \\ :native
      ) do
    body = CentralBody.earth()
    unless scene.body === body, do: raise(ArgumentError, "refined reference bounds require Earth")
    tables = TrajectoryBlocks.with_tables(assets, tables)
    {sampler, subset_sampler} = AnchorSampler.projectable!(assets, body, step, tables)
    radius = body.equatorial_radius_km
    acceleration = body.mu_km3_s2 / (radius * radius) * (1 + 6 * abs(body.j2))
    samples = scene.environment_config.samples

    rotation_rate = CachedEnvironment.angular_speed_bound()

    if coarse_s && not (is_integer(coarse_s) and coarse_s in 15..30),
      do: raise(ArgumentError, "coarse surface block must be in 15..30 seconds")

    stride = if coarse_s, do: max(1, floor(coarse_s / step)), else: 16
    sun_rate = if coarse_s, do: Blocks.sun_rate(samples)

    adapters =
      for model <- Enum.uniq_by(requests, & &1.model) |> Enum.map(& &1.model),
          adapter = Discovery.adapter(model),
          into: %{},
          do: {model, adapter}

    context =
      Map.new(adapters, fn {model, adapter} ->
        {model,
         adapter.prepare(assets, requests, scene, if(sun_rate, do: rotation_rate + sun_rate))}
      end)

    # A packed index covers one model. Mixed models use the shared scalar screen.
    {model, native} =
      case Map.to_list(adapters) do
        [{model, adapter}] -> {model, adapter.native()}
        _ -> {nil, nil}
      end

    known = SiteIndex.keys(requests)
    sites = SiteIndex.from_keys(known, scene.body)

    # Prepared optics are shared across spacecraft with identical payloads.

    payload_sites =
      if native && interior_lookback && sun_rate && interior_lookback >= 1 &&
           trunc(interior_lookback) == interior_lookback do
        assets
        |> Enum.map(& &1.capabilities[model])
        |> Enum.reject(&is_nil/1)
        |> Enum.uniq()
        |> Map.new(fn payload ->
          {payload, native.index(requests, payload, scene, step, interior_lookback)}
        end)
      else
        %{}
      end

    bounds =
      Map.new(assets, fn asset ->
        source = Map.get_lazy(tables, asset.id, fn -> asset.trajectory.states end)

        prepared_sites = payload_sites[asset.capabilities[model]]

        build = fn source ->
          source = resolve_source(source)
          acceleration = bound(source, acceleration)
          anchors = anchor_states(source)

          count =
            case source do
              %TrajectoryBlocks{size: size} -> size
              states when is_list(states) -> length(states)
              _ -> 0
            end

          legacy_balls =
            if limb? or is_nil(coarse_s) do
              for states <- blocks(anchors, 16),
                  do: {hd(states), ball(states, step, radius, acceleration)}
            else
              []
            end

          balls = if limb?, do: {Enum.map(legacy_balls, &elem(&1, 1)), source}

          search =
            if backend == :native && coarse_s && bounds_mode && count in 2..100_000 &&
                 native && native.available?() do
              Orbital.Astro.Trajectory.prepare(
                scene,
                native_anchors(source),
                step,
                model(source)
              )
            end

          fast =
            if search && stride == 1 && step >= 15 do
              native.screen(search, prepared_sites, count, [
                rotation_rate,
                sun_rate,
                acceleration,
                radius,
                interior_lookback
              ])
            end

          if fast do
            {rotating, visible, levels, interiors} = fast

            {List.to_tuple(rotating), balls, visible, levels,
             {interior_lookback, interiors, search}}
          else
            {rotating, coarse} =
              if coarse_s do
                for [a | _] = states <- blocks(anchors, stride) do
                  ball = centered_ball(states, step, radius, acceleration)
                  fixed = rotating_ball(ball, scene, a, rotation_rate)

                  {fixed, Blocks.block(fixed, ball, scene, a, rotation_rate, sun_rate)}
                end
                |> Enum.unzip()
                |> then(fn {fixed, certificates} -> {fixed, List.to_tuple(certificates)} end)
              else
                {Enum.map(legacy_balls, fn {a, ball} ->
                   rotating_ball(ball, scene, a, rotation_rate)
                 end), nil}
              end

            # On a dense anchor mesh, tighten only still-possible spans with smaller
            # enclosures before starting an expensive fine event search.
            finer =
              cond do
                coarse_s && stride >= 4 ->
                  for [a | _] = states <- blocks(anchors, max(1, div(stride, 4))) do
                    ball = centered_ball(states, step, radius, acceleration)
                    fixed = rotating_ball(ball, scene, a, rotation_rate)
                    Blocks.block(fixed, ball, scene, a, rotation_rate, sun_rate)
                  end
                  |> List.to_tuple()

                coarse_s && step >= 15 ->
                  for [a, b] <- blocks(anchors, 1),
                      {state, ball} <- subinterval_balls(a, b, step, radius, acceleration) do
                    fixed = rotating_ball(ball, scene, state, rotation_rate)
                    Blocks.block(fixed, ball, scene, state, rotation_rate, sun_rate)
                  end
                  |> List.to_tuple()

                true ->
                  nil
              end

            levels = if coarse, do: Enum.reject([coarse, finer], &is_nil/1)

            interiors =
              if prepared_sites && prepared_sites != %{} do
                native.interiors(
                  anchors,
                  scene,
                  {rotation_rate, sun_rate, interior_lookback, acceleration},
                  sites,
                  prepared_sites
                )
              end

            {List.to_tuple(rotating), balls, SiteIndex.intervals(sites, rotating), levels,
             {interior_lookback, interiors, search}}
          end
        end

        {asset.id,
         if(bounds_mode, do: {:deferred, make_ref(), source, build}, else: build.(source))}
      end)

    lookup = lookup(sampler, scene, bounds, known, context)

    limb_for = fn owner_sampler, asset_bounds ->
      if limb? do
        fn current_sampler, current_scene, query ->
          {id, kind} =
            case query do
              {:moving_cells, id} -> {id, :moving_cells}
              {:path_anchors, id} -> {id, :path_anchors}
              {:standby_cells, id} -> {id, :standby_cells}
              {:centered_cells, id} -> {id, :centered_cells}
              id -> {id, :limb}
            end

          if current_sampler === owner_sampler and current_scene === scene do
            case Map.get(asset_bounds, id) do
              {:deferred, ref, source, _} ->
                # Final limb replay needs only motion balls. Building the site
                # index or native optical certificates here repeats discovery.
                TrajectoryBlocks.screen_bounds(
                  {:deferred, {ref, kind}, source,
                   fn table ->
                     motion_bounds(table, kind, step, radius, acceleration)
                   end}
                )

              {_, {balls, source}, _, _, _} ->
                if kind == :limb,
                  do: balls,
                  else: motion_bounds(source, kind, step, radius, acceleration)

              nil ->
                []
            end
          else
            []
          end
        end
      end
    end

    # Limb queries never build discovery's site or optical indexes. Avoid
    # copying those closures with each trajectory when replay runs elsewhere.
    motion_sources =
      Map.new(bounds, fn
        {id, {:deferred, ref, source, _}} -> {id, {:deferred, ref, source, nil}}
        entry -> entry
      end)

    path_state = limb_for.(sampler, motion_sources)

    subset = fn selection ->
      {purpose, selection} =
        case selection do
          {purpose, ids} when purpose in [:replay, :horizon] -> {purpose, ids}
          other -> {:discovery, other}
        end

      {ids, shard_sampler, packed} =
        case selection do
          {:portable, ids} ->
            {sampler, packed} = subset_sampler.({:portable_with_tables, ids})
            {ids, sampler, packed}

          ids ->
            {ids, subset_sampler.(ids), %{}}
        end

      projected =
        Map.new(Map.take(bounds, ids), fn
          {id, {:deferred, ref, _, build}} when is_map_key(packed, id) ->
            {id, {:deferred, ref, Map.fetch!(packed, id), build}}

          {id, {:deferred, ref, fetch, build}} when is_function(fetch, 0) ->
            {id, {:deferred, ref, fetch.(), build}}

          entry ->
            entry
        end)

      case purpose do
        :horizon ->
          # A hold proof reads only the trajectory source. Discovery closures
          # retain the full site index and prepared optical certificates.
          sources =
            Map.new(projected, fn
              {id, {:deferred, ref, source, _}} -> {id, {:deferred, ref, source, nil}}
              {id, {_, {_, source}, _, _, _}} -> {id, {:deferred, make_ref(), source, nil}}
            end)

          fn -> {shard_sampler, nil, limb_for.(shard_sampler, sources)} end

        :replay ->
          fn ->
            {shard_sampler, lookup(shard_sampler, scene, projected, known, context),
             limb_for.(shard_sampler, projected)}
          end

        :discovery ->
          fn ->
            # Small screens are built once on the discovery node. Their temporary
            # allocations die with the task before the worker starts sampling.
            prepare = fn -> resolve_bounds(projected, scene) end

            ready =
              if bounds_mode == :worker_task,
                do: TrajectoryBlocks.prepare!(prepare),
                else: prepare.()

            {shard_sampler, lookup(shard_sampler, scene, ready, known, context)}
          end
      end
    end

    {sampler, lookup, path_state, subset}
  end

  defp resolve_bounds(projected, scene) do
    # Rotating balls and surface bounds sample the same anchor epochs.
    Provider.with_epoch_cache(scene, fn ->
      Map.new(projected, fn {id, value} -> {id, TrajectoryBlocks.screen_bounds(value)} end)
    end)
  end

  defp resolve_source(fetch) when is_function(fetch, 0), do: fetch.()
  defp resolve_source(source), do: source
  defp bound(%TrajectoryBlocks{reconstruction: {:cubic, a}}, _) when is_number(a), do: a
  defp bound(_, a), do: a
  defp model(%TrajectoryBlocks{reconstruction: {:cubic, a}}) when is_number(a), do: :cubic
  defp model(_), do: :zonal

  defp motion_bounds(source, kind, step, radius, acceleration) do
    table = resolve_source(source)
    motion_balls(table, kind, step, radius, bound(table, acceleration))
  end

  defp motion_balls(source, :moving_cells, step, radius, acceleration) do
    # Keep the full day off the worker heap across resource replay. Unknown
    # cells leave gaps, which can never yield a certificate.
    for [a, b] <- blocks(anchor_states(source), 1),
        {_, {left, right, {x, y, z}, reach}} <-
          subinterval_balls(a, b, step, radius, acceleration),
        into: <<>>,
        do:
          <<left::float-native, right::float-native, x::float-native, y::float-native,
            z::float-native, reach::float-native>>
  end

  defp motion_balls(source, :path_anchors, step, _, _) do
    Orbital.MissionReference.ReferenceResolution.Hold.pack(
      native_anchors(source),
      step,
      model(source)
    )
  end

  defp motion_balls(source, :standby_cells, step, radius, acceleration) do
    cells =
      for [a, b] <- blocks(anchor_states(source), 1),
          {_, ball} <- subinterval_balls(a, b, step, radius, acceleration),
          do: ball

    {step, cells}
  end

  defp motion_balls(source, :centered_cells, step, radius, acceleration) do
    for states <- blocks(anchor_states(source), 1),
        do: centered_ball(states, step, radius, acceleration)
  end

  defp motion_balls(source, :limb, step, radius, acceleration) do
    for states <- blocks(anchor_states(source), 16),
        do: ball(states, step, radius, acceleration)
  end

  defp native_anchors(fetch) when is_function(fetch, 0), do: native_anchors(fetch.())

  defp native_anchors(%TrajectoryBlocks{first: first} = table) do
    if first.epoch.scale == :utc and Frame.compatible?(first.frame, Frame.earth_inertial_j2000()),
      do: TrajectoryBlocks.scheduling_rows(table),
      else: TrajectoryBlocks.states(table)
  end

  defp native_anchors(states), do: states

  defp anchor_states(fetch) when is_function(fetch, 0), do: anchor_states(fetch.())
  defp anchor_states(%TrajectoryBlocks{} = table), do: TrajectoryBlocks.states(table)
  defp anchor_states(states), do: states

  defp lookup(sampler, scene, bounds, known, context) do
    fn current_sampler, current_scene, asset, query ->
      if current_sampler === sampler and current_scene === scene do
        {rotating, _, sites, coarse, certificates} =
          TrajectoryBlocks.screen_bounds(
            Map.get(bounds, asset && asset.id, {{}, nil, %{}, nil, {nil, nil, nil}})
          )

        case query do
          :search_source ->
            elem(certificates, 2)

          {:interiors, lookback, request, session} ->
            with {bound_lookback, indexed, _} when bound_lookback == lookback and is_map(indexed) <-
                   certificates,
                 {packed, spans} <- Map.get(indexed, request.id),
                 native when not is_nil(native) <- Discovery.native(request.model),
                 true <- packed == native.pack_site(session) do
              spans
            else
              _ -> []
            end

          :discovery_context ->
            context

          :known_sites ->
            known

          :coarse_levels ->
            coarse

          :site_hits ->
            states = asset.trajectory.states

            if covers?(
                 rotating,
                 Orbital.Foundation.Epoch.to_seconds(hd(states).epoch),
                 Orbital.Foundation.Epoch.to_seconds(List.last(states).epoch)
               ) and
                 Enum.all?(Tuple.to_list(rotating), fn {_, _, center, _} -> center != :unknown end),
               do: sites

          {:candidate_intervals, request, session} ->
            if covers?(rotating, request.starts_at_s, request.ends_at_s) do
              spans =
                Map.get(sites, SiteIndex.key(request.subject))

              with true <- is_list(spans) and not is_nil(coarse),
                   adapter when not is_nil(adapter) <- Discovery.adapter(request.model),
                   filter when is_function(filter, 2) <-
                     adapter.filter(session, context[request.model]) do
                filter.(coarse, spans)
              else
                _ -> spans
              end
            end

          request ->
            states = asset.trajectory.states

            start =
              max(Orbital.Foundation.Epoch.to_seconds(hd(states).epoch), request.starts_at_s)

            stop =
              min(Orbital.Foundation.Epoch.to_seconds(List.last(states).epoch), request.ends_at_s)

            exclude(
              rotating,
              scene.body,
              request,
              start,
              stop,
              Map.get(asset.trajectory, :assumptions)["trajectory_provider"]
            )
        end
      end
    end
  end

  @impl true
  def request_selector(policy, assets, requests, scene) do
    if bind = projected_selector(policy, assets, requests, scene) do
      fn asset -> bind.(asset, policy) end
    end
  end

  @impl true
  def projected_selector(
        %{screening_state: lookup, state_at: sampler} = refinement,
        assets,
        requests,
        scene
      )
      when is_function(lookup, 4) do
    if Function.info(lookup, :module) == {:module, __MODULE__} do
      case lookup.(sampler, scene, nil, :known_sites) do
        %MapSet{} = known ->
          select =
            Orbital.MissionReference.ReferenceResolution.SiteRequests.selector(
              assets,
              requests,
              scene,
              known,
              lookup.(sampler, scene, nil, :discovery_context),
              refinement.summarize_empty_intervals
            )

          # Match the request limit of the packed screen in native.index/5.
          bounded? = length(requests) <= 4096

          fn asset, local ->
            plan? = bounded? and Map.get(local, :plan_pairs, false)

            select.(
              asset,
              fn a, query ->
                local.screening_state.(local.state_at, scene, a, query)
              end,
              plan?
            )
          end

        _ ->
          nil
      end
    end
  end

  def projected_selector(_, _, _, _), do: nil

  @impl true
  def exclusion(refinement, asset, session, request),
    do: exclusion(refinement.screening_state, refinement.state_at, asset, session, request)

  @impl true
  def candidate_intervals(
        refinement,
        asset,
        %{scene: scene} = session,
        %{subject: target} = request
      )
      when is_number(target.altitude_km) do
    lookup = refinement.screening_state

    if is_function(lookup, 4) and Function.info(lookup, :module) == {:module, __MODULE__} and
         PairScreen.module_for(request) == SampledScreen do
      lookup.(refinement.state_at, scene, asset, {:candidate_intervals, request, session})
    end
  end

  def candidate_intervals(_, _, _, _), do: nil

  @impl true
  def search_batch(
        %{screening_state: lookup, summarize_empty_intervals: true} = refinement,
        asset,
        requests,
        scene,
        policy
      )
      when is_function(lookup, 4) do
    with {:module, __MODULE__} <- Function.info(lookup, :module),
         [%{model: model} | _] <- requests,
         native when not is_nil(native) <- Discovery.native(model),
         true <- native.available?(),
         {:ok, payload} <- Map.fetch(asset.capabilities, model),
         %Orbital.Astro.Trajectory{} = source <-
           lookup.(refinement.state_at, scene, asset, :search_source) do
      inputs =
        for %{model: ^model, segment: nil, subject: %{altitude_km: h}} = q <- requests,
            is_number(h),
            q.starts_at_s < q.ends_at_s,
            {session, _, spans} when is_list(spans) <- [
              pair_plan(refinement, asset, q, payload, scene)
            ] do
          {q, session, spans, certified_interiors(refinement, asset, session, q)}
        end

      native.run(source, inputs, refinement, policy)
    else
      _ -> %{}
    end
  end

  def search_batch(_, _, _, _, _), do: %{}

  defp pair_plan(refinement, asset, request, payload, scene) do
    Map.get_lazy(Map.get(refinement, :pair_plans, %{}), request.id, fn ->
      case request.model.prepare(request, payload, scene) do
        {:ok, session, assumptions} ->
          {session, assumptions, candidate_intervals(refinement, asset, session, request)}

        _ ->
          nil
      end
    end)
  end

  @impl true
  def certified_interiors(
        refinement,
        asset,
        %{scene: scene} = session,
        %{subject: %{altitude_km: h}, segment: nil} =
          request
      )
      when is_number(h) do
    lookup = refinement.screening_state

    if is_function(lookup, 4) && Function.info(lookup, :module) == {:module, __MODULE__},
      do:
        lookup.(
          refinement.state_at,
          scene,
          asset,
          {:interiors, refinement.tracking_lookback_s, request, session}
        ) || [],
      else: []
  end

  def certified_interiors(_, _, _, _), do: []

  @impl true
  def indexed_samples(
        %{minimum_sample_count: n} = refinement,
        asset,
        %{segment: nil} = request,
        scene,
        scan_step,
        full
      )
      when n > 1 do
    # Charge the very same certified spans the compact event search will scan.
    # Other models and non-summary runs retain their horizon-only estimate.
    intervals =
      with true <- Map.get(refinement, :summarize_empty_intervals, false),
           model = request.model,
           adapter when not is_nil(adapter) <- Discovery.adapter(model),
           {:ok, payload} <- Map.fetch(asset.capabilities, model),
           {_, _, spans} <- pair_plan(refinement, asset, request, payload, scene) do
        spans
      else
        _ -> candidate_intervals(refinement, asset, %{scene: scene}, request)
      end

    case intervals do
      spans when is_list(spans) ->
        first = Orbital.Foundation.Epoch.to_seconds(hd(asset.trajectory.states).epoch)
        last = Orbital.Foundation.Epoch.to_seconds(List.last(asset.trajectory.states).epoch)
        # Charge the finer of the output and event grids. For each span allow
        # both touching edge cells and the possibly shortened final grid cell.
        step = min((last - first) / (n - 1), scan_step)

        Enum.reduce(spans, 0, fn {a, b}, count ->
          count + ceil((b - a) / step) + 4
        end)
        |> min(full)

      nil ->
        full
    end
  end

  def indexed_samples(_, _, _, _, _, full), do: full

  @impl true
  def position_cells(refinement, asset, scene) do
    lookup = refinement.path_state

    if is_function(lookup, 3) and Function.info(lookup, :module) == {:module, __MODULE__},
      do: lookup.(refinement.state_at, scene, {:moving_cells, asset.id})
  end

  @impl true
  def interval_proofs(cache, asset, plan, mode) do
    limb =
      {"limb_interval_proofs", "interval_proof_index",
       Orbital.MissionAnalysis.Budget.time_stage("limb_certificate", fn ->
         proof = LimbIntervals.prepare(cache, asset, plan)
         Orbital.MissionAnalysis.Budget.count_stage("limb_certificate_count", length(proof))
         proof
       end)}

    others = check_proofs(cache, asset, plan, mode)

    for {_table, _field, rows} = proofs <- [limb | others], rows != [], do: proofs
  end

  defp check_proofs(%{path: %{sessions: sessions}} = cache, asset, plan, mode) do
    sessions
    |> Enum.flat_map(fn
      {{id, _rule}, %{module: module}} when id == asset.id -> [module]
      _ -> []
    end)
    |> Enum.uniq()
    |> Enum.filter(&(&1 in Map.get(cache.limb_refinement, :interval_checks, [])))
    |> Enum.sort()
    |> Enum.flat_map(&List.wrap(Check.interval_proofs(&1, cache, asset, plan, mode)))
  end

  defp check_proofs(_, _, _, _), do: []

  @impl true
  def trajectory(refinement, asset, scene, a, b) do
    if covered = covered_anchors(refinement, asset, scene, a, b) do
      {rows, step, model} = covered
      Orbital.Astro.Trajectory.prepare(scene, rows, step, model)
    end
  end

  defp covered_anchors(refinement, asset, scene, a, b) do
    lookup = refinement.path_state

    with true <-
           is_function(lookup, 3) and Function.info(lookup, :module) == {:module, __MODULE__},
         %SphericalScene{environment_provider: CachedEnvironment, time_scale: :utc} <- scene,
         true <- Provider.covers_span?(scene, a, b),
         {first, step, rows, model} <-
           lookup.(refinement.state_at, scene, {:path_anchors, asset.id}),
         true <- a >= first and b <= first + (div(byte_size(rows), 56) - 1) * step do
      {rows, step, model}
    else
      _ -> nil
    end
  end

  @impl true
  def idle_horizon(refinement, asset, plan, terminal, state_at, cache) do
    alias Orbital.MissionAnalysis.Budget

    Budget.time_stage("idle_horizon_preparation", fn ->
      case ReferenceResolution.Standby.certify(refinement, asset, plan, terminal, state_at, cache) do
        %{} = proof ->
          Budget.count_stage("idle_horizon_certified")
          proof

        reason ->
          Budget.count_stage("idle_horizon_fallback_" <> Atom.to_string(reason))
          nil
      end
    end)
  end

  @impl true
  def standby(refinement, asset, policy, state_at, cache) do
    ReferenceResolution.Standby.prepare(refinement, asset, policy, state_at, cache)
  end

  @impl true
  def terminal_energy(refinement, asset, policy, cache),
    do: IdleBattery.prepare_route(asset, policy, refinement, cache)

  @impl true
  def reserve_certificate(model, _asset, segments, {:route, prepared}, policy, _state_at, _cache) do
    IdleBattery.route(model.session, segments, prepared, policy)
  end

  def reserve_certificate(model, asset, segments, grids, policy, state_at, cache) do
    Orbital.MissionAnalysis.Budget.time_stage("idle_reserve_certificate", fn ->
      proof = IdleBattery.certify(model, asset, segments, grids, policy, state_at, cache)

      Orbital.MissionAnalysis.Budget.count_stage(
        "idle_reserve_certificate_count",
        if(is_map(proof), do: 1, else: 0)
      )

      proof
    end)
  end

  @impl true
  def horizon_projector(%{path_state: lookup} = refinement, scene) do
    if is_function(lookup, 3) and local_discovery?(refinement) and
         Orbital.Astro.Environment.Provider.deterministic?(scene) and
         refinement.discovery_shard.(
           refinement.state_at,
           refinement.screening_state,
           scene,
           {:horizon_source, lookup}
         ) do
      projector(refinement, scene, :horizon)
    end
  end

  @impl true
  def resource_projector(refinement, scene) do
    if local_discovery?(refinement), do: projector(refinement, scene, :replay)
  end

  defp projector(refinement, scene, purpose) do
    template = %{
      refinement
      | state_at: nil,
        screening_state: nil,
        path_state: nil,
        discovery_shard: nil
    }

    fn id ->
      shard =
        refinement.discovery_shard.(
          refinement.state_at,
          refinement.screening_state,
          scene,
          {purpose, [id]}
        )

      fn ->
        {sample, screen, limb} = shard.()
        %{template | state_at: sample, screening_state: screen, path_state: limb}
      end
    end
  end

  @impl true
  def portable_discovery?(refinement), do: local_discovery?(refinement)

  @impl true
  def local_discovery?(%{discovery_shard: shard}),
    do: is_function(shard, 4) and Function.info(shard, :module) == {:module, ReferenceResolution}

  def exclusion(lookup, sampler, asset, %{scene: scene}, %{subject: target} = request)
      when is_function(lookup, 4) and is_number(target.altitude_km) do
    if PairScreen.module_for(request) == SampledScreen and
         Function.info(lookup, :module) == {:module, __MODULE__},
       do: lookup.(sampler, scene, asset, request)
  end

  def exclusion(_, _, _, _, _), do: nil

  @impl true
  def within_budget?(_, _, _, %{screening_state: nil}, _), do: false

  def within_budget?(assets, requests, context, refinement, limit) do
    Enum.reduce_while(assets, 0, fn asset, used ->
      survivors =
        Enum.count(requests, fn request ->
          request.segment != nil or
            is_nil(
              exclusion(
                refinement.screening_state,
                refinement.state_at,
                asset,
                %{scene: context},
                request
              )
            )
        end)

      used =
        used +
          survivors *
            max(Map.get(refinement, :minimum_sample_count, 0), length(asset.trajectory.states))

      if used > limit, do: {:halt, used}, else: {:cont, used}
    end) <= limit
  end

  defp blocks(anchors, stride) do
    anchors |> Stream.chunk_every(stride + 1, stride, []) |> Stream.reject(&(length(&1) < 2))
  end

  # For a subinterval [u,v] measured from the ORIGINAL anchor, the local
  # RK4 position lies in a ball around its linear prediction at (u+v)/2.
  # Its acceleration residual is bounded by A*v²/2, including all preceding
  # time in that anchor interval. No new propagation anchors are introduced.
  defp subinterval_balls(a, b, step, radius, accel) do
    start = Orbital.Foundation.Epoch.to_seconds(a.epoch)
    stop = Orbital.Foundation.Epoch.to_seconds(b.epoch)
    h = stop - start
    speed = Vector3.norm(a.velocity_km_s)

    exterior =
      h > 0 and h <= step and
        Vector3.norm(a.position_km) - h * (speed + h * accel) - 1.0e-6 > radius

    if exterior do
      for i <- 0..3 do
        left = start + h * i / 4
        right = if i == 3, do: stop, else: start + h * (i + 1) / 4
        u = left - start
        v = right - start
        center = Vector3.add(a.position_km, Vector3.scale(a.velocity_km_s, (u + v) / 2))
        reach = speed * (v - u) / 2 + accel * v * v / 2 + 1.0e-6
        # At the right endpoint the sampler selects the next stored anchor.
        reach =
          if i == 3,
            do: max(reach, Vector3.norm(Vector3.subtract(b.position_km, center)) + 1.0e-6),
            else: reach

        state = %{a | epoch: Orbital.Foundation.Epoch.new!(left, a.epoch.scale)}
        {state, {left, right, center, reach}}
      end
    else
      [{a, {start, stop, :unknown, 0}}]
    end
  end

  # For any local RK4 query after an anchor, r(t) = p + t*v +
  # t²*(a1+a2+a3)/6. Once the exterior-stage test succeeds, the residual
  # is bounded by A*t²/2. A Euclidean ball enclosing both endpoints of
  # the straight segment encloses every interpolation point on it.
  defp centered_ball([a | _] = states, step, radius, accel) do
    b = List.last(states)
    center = Vector3.scale(Vector3.add(a.position_km, b.position_km), 0.5)
    start = Orbital.Foundation.Epoch.to_seconds(a.epoch)
    stop = Orbital.Foundation.Epoch.to_seconds(b.epoch)

    d =
      states
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.reduce_while(Vector3.norm(Vector3.subtract(b.position_km, center)), fn [p, q],
                                                                                     reach ->
        # Bound the same absolute float interval that the scheduling kernel will search.
        h =
          Orbital.Foundation.Epoch.to_seconds(q.epoch) -
            Orbital.Foundation.Epoch.to_seconds(p.epoch)

        stage_reach = h * (Vector3.norm(p.velocity_km_s) + h * accel) + 1.0e-6

        if h > 0 and h <= step and Vector3.norm(p.position_km) - stage_reach > radius do
          v0 = Vector3.subtract(p.position_km, center)
          v1 = Vector3.add(v0, Vector3.scale(p.velocity_km_s, h))
          line = max(Vector3.norm(v0), Vector3.norm(v1))
          {:cont, max(reach, line + 0.5 * accel * h * h + 1.0e-6)}
        else
          {:halt, nil}
        end
      end)

    if d, do: {start, stop, center, d}, else: {start, stop, :unknown, 0}
  end

  defp ball([a | _] = states, step, radius, accel) do
    b = List.last(states)
    start = Orbital.Foundation.Epoch.to_seconds(a.epoch)
    stop = Orbital.Foundation.Epoch.to_seconds(b.epoch)
    center = a.position_km
    # For each anchor interval the four RK4 stage positions and the output
    # lie within h*(|v|+h*A) of its anchor, provided that ball is exterior.
    # Induction over k1..k4 then justifies using the exterior J2 bound A.
    # Include the final stored anchor independently, including rounded epochs.
    distances =
      states
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.reduce_while(0.0, fn [p, q], max_d ->
        # Bound the same absolute float interval that the scheduling kernel will search.
        h =
          Orbital.Foundation.Epoch.to_seconds(q.epoch) -
            Orbital.Foundation.Epoch.to_seconds(p.epoch)

        d = h * (Vector3.norm(p.velocity_km_s) + h * accel) + 1.0e-6

        if h > 0 and h <= step and Vector3.norm(p.position_km) - d > radius do
          {:cont, max(max_d, Vector3.norm(Vector3.subtract(p.position_km, center)) + d)}
        else
          {:halt, nil}
        end
      end)

    if is_number(distances) do
      d = max(distances, Vector3.norm(Vector3.subtract(b.position_km, center)))
      {start, stop, center, d}
    else
      {start, stop, :unknown, 0}
    end
  end

  defp rotating_ball({start, stop, center, d}, scene, a, omega) do
    with true <- center != :unknown,
         {:ok, env} <- SphericalScene.environment_at(scene, a) do
      r = Vector3.norm(center)
      # A rotation through theta moves a vector by at most |vector|*|theta|.
      # The campaign rotation angle is piecewise linear between dataset knots.
      reach = d + r * omega * (stop - start) + 1.0e-6
      {start, stop, SphericalScene.fixed(env, center), reach}
    else
      _ -> {start, stop, :unknown, 0}
    end
  end

  defp covers?({}, _, _), do: false

  defp covers?(balls, start, stop) do
    {first, _, _, _} = elem(balls, 0)
    {_, last, _, _} = elem(balls, tuple_size(balls) - 1)
    first <= start and stop <= last
  end

  defp exclude(balls, body, request, start, stop, provider) do
    {up, origin} = Orbital.Astro.AccessGeometry.site(request.subject, body)
    offset = Vector3.dot(up, origin)
    n = tuple_size(balls)

    if start < stop and covers?(balls, start, stop) do
      first = first_touching(balls, request.starts_at_s, 0, n)

      horizon(balls, first, request.ends_at_s, up, offset, nil, 0)
      |> case do
        {upper, count} when count > 0 ->
          %{
            "method" =>
              if(provider,
                do: "cubic_hermite_rotating_horizon_enclosure",
                else: "j2_rk4_rotating_horizon_enclosure"
              ),
            "upper_horizon_numerator_km" => upper,
            "checked_blocks" => count
          }

        _ ->
          nil
      end
    end
  end

  # Closed enclosures include a block ending exactly at the request start.
  defp first_touching(_, _, i, i), do: i

  defp first_touching(balls, start, lo, hi) do
    mid = div(lo + hi, 2)

    if elem(elem(balls, mid), 1) < start,
      do: first_touching(balls, start, mid + 1, hi),
      else: first_touching(balls, start, lo, mid)
  end

  defp horizon(balls, i, _, _, _, upper, n) when i == tuple_size(balls), do: {upper, n}

  defp horizon(balls, i, stop, up, offset, upper, n) do
    case elem(balls, i) do
      {a, _, _, _} when a > stop ->
        {upper, n}

      {_, _, :unknown, _} ->
        nil

      {_, _, center, reach} ->
        bound = Vector3.dot(center, up) + reach - offset

        if bound < 0 do
          horizon(
            balls,
            i + 1,
            stop,
            up,
            offset,
            if(upper, do: max(upper, bound), else: bound),
            n + 1
          )
        end
    end
  end
end
