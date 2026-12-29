defmodule Orbital.Events.Events.Products do
  @moduledoc """
  Study event products evaluated by the shared scalar search on an explicitly
  declared dense or cubic-Hermite trajectory interpolant. Root bounds apply to that
  interpolant, not to propagation accuracy. Incomplete searches fail closed.
  """
  alias Orbital.{
    Astro.AccessGeometry,
    Foundation.CentralBody,
    Foundation.Epoch,
    Events.EventSearch
  }

  alias Orbital.Events.EventSearch.{Function, Source}
  alias Orbital.Events.{Access, SampledBoundary, WindowMargins}

  def capabilities(kind, surface_model \\ :reference_ellipsoid) do
    if kind == :finite_sun_spherical_occultation do
      Orbital.Events.EventDetectors.Eclipses.capabilities()
    else
      caps = search_capabilities(kind, surface_model)

      if kind in [:ground_station_access, :target_visibility],
        do: Map.put(caps, :site_frames, [:itrf, :moon_me, :moon_pa, :iau_moon]),
        else: caps
    end
  end

  @doc "The terrestrial ellipsoid and Earth orientation path used by Earth-only execution policies."
  def earth_access_capability,
    do: search_capabilities(:ground_station_access, :reference_ellipsoid)

  defp search_capabilities(kind, surface_model) do
    %{
      detector: :shared_event_search,
      model: kind,
      validation_level: :analysis,
      interpolation: :cubic_hermite,
      boundary_refinement: :shared_scalar_bisection,
      timing_policy: :bounded_root_on_explicit_state_source,
      known_limits:
        physics_limits(kind, surface_model) ++
          [:interpolated_state_source, :search_policy_limited, :analysis_only]
    }
  end

  defp physics_limits(kind, shape) when kind in [:ground_station_access, :target_visibility],
    do: [shape, :earth_orientation_source, :no_refraction, :no_terrain_mask]

  defp physics_limits(:field_of_view, _), do: [:epoch_only_pointing, :point_target]
  defp physics_limits(_, :geodetic_coordinates), do: []
  defp physics_limits(_, _), do: [:geocentric_spherical_coordinates]

  @doc "Prepare terrestrial positions on the event scan grid for all sites of this trajectory."
  def surface_samples(trajectory, orientation) do
    source = Source.from_trajectory!(trajectory, interpolation: Source.interpolation(trajectory))
    step = controls(source, trajectory, [])[:max_check_step_s]
    evaluation_epochs = Enum.sort(scan_times(source, step))

    states =
      Enum.map(evaluation_epochs, fn t ->
        {:ok, state} = source.sampler.(t)
        state
      end)

    {:ok, samples} = AccessGeometry.prepare_samples(orientation, states)
    samples
  rescue
    # Invalid trajectories retain the individual product's normal error reporting.
    _ in [ArgumentError, MatchError, FunctionClauseError] -> orientation
  end

  defp scan_times(source, step) do
    first = Orbital.Foundation.Epoch.to_seconds(source.start)
    last = Orbital.Foundation.Epoch.to_seconds(source.stop)
    epochs = EventSearch.scan_epochs(first, last, step, ceil((last - first) / step))

    # Window classification also samples the midpoint of each unsplit scan interval.
    midpoints = Enum.zip_with(epochs, tl(epochs), fn a, b -> a + (b - a) / 2 end)
    epochs ++ midpoints
  end

  @doc """
  Return one access result per station in input order, including duplicate IDs.
  Shares the trajectory scan grid and batches margin projections at equal epochs.
  Each entry has the same success or error shape as an individual access/2 call.
  """
  def access_many(trajectory, stations, opts) when is_list(stations) do
    individual = fn -> Enum.map(stations, &access(trajectory, [ground_station: &1] ++ opts)) end

    try do
      with {:ok, body, timeline} <- ground_context(trajectory, opts),
           {:ok, config} <- WindowMargins.options(trajectory, opts),
           source =
             Source.from_trajectory!(trajectory, interpolation: Source.interpolation(trajectory)),
           [] <- Map.get(source.provenance, "discontinuities_s", []),
           controls = controls(source, trajectory, opts),
           batch = %{source: source, controls: controls, config: config},
           {:ok, rows} <- station_batches(trajectory, stations, opts, body, timeline, batch),
           {:ok, results} <-
             if(config, do: WindowMargins.analyze_many(config, rows), else: {:ok, rows}) do
        Enum.map(results, &{:ok, &1})
      else
        # Preserve per-station errors and successful siblings on partial failure.
        _ -> individual.()
      end
    rescue
      _ in [ArgumentError, MatchError, FunctionClauseError, KeyError] -> individual.()
    end
  end

  defp station_batches(tr, stations, opts, body, timeline, batch) do
    input = if batch.source.anchors, do: Access.prepare(tr.states, timeline)

    batch =
      if input,
        do: batch,
        else: %{batch | source: cached_source(batch.source, batch.controls[:max_check_step_s])}

    # Bound decoded temporary storage independently of the catalog size.
    stations
    |> Enum.chunk_every(16)
    |> SampledBoundary.map(fn chunk ->
      locations = Enum.map(chunk, &Access.location(AccessGeometry.site(&1, body), &1))

      reports =
        Access.ground(input, locations, batch.controls) || List.duplicate(nil, length(chunk))

      SampledBoundary.map(Enum.zip(chunk, reports), fn {station, report} ->
        ground_product(
          tr,
          opts,
          :ground_station_access,
          :ground_station,
          station,
          body,
          timeline,
          Map.put(batch, :native, report)
        )
      end)
    end)
    |> case do
      {:ok, chunks} -> {:ok, Enum.concat(chunks)}
      error -> error
    end
  end

  defp cached_source(source, step) do
    states = Map.new(scan_times(source, step), &{&1, source.sampler.(&1)})
    %{source | sampler: fn t -> Map.get_lazy(states, t, fn -> source.sampler.(t) end) end}
  end

  def access(trajectory, opts),
    do: ground(trajectory, opts, :ground_station_access, :ground_station)

  def visibility(trajectory, opts), do: ground(trajectory, opts, :target_visibility, :target)

  @doc "Circular field of view for a target Source and an epoch-only pointing callback."
  def field_of_view(trajectory, opts) do
    f =
      Orbital.Events.EventDetectors.Geometry.field_of_view(
        "field_of_view",
        Keyword.fetch!(opts, :target),
        Keyword.fetch!(opts, :pose_at),
        Keyword.fetch!(opts, :boresight_body),
        Keyword.fetch!(opts, :half_angle_deg),
        value_tolerance: 1.0e-12
      )

    run(trajectory, f, opts, :field_of_view, fn _ -> %{geometry: f.assumptions} end)
  rescue
    e in [ArgumentError, KeyError] -> {:error, {:invalid_event_search, Exception.message(e)}}
  end

  defp ground_context(trajectory, opts) do
    body = Keyword.get(opts, :central_body, CentralBody.earth())
    unless Keyword.has_key?(opts, :site_orientation), do: validate_frame!(trajectory, body)

    with {:ok, timeline} <- AccessGeometry.for_site(body, trajectory.states, opts),
         do: {:ok, body, timeline}
  end

  defp ground(trajectory, opts, type, key) do
    object = Keyword.fetch!(opts, key)

    with {:ok, body, timeline} <- ground_context(trajectory, opts) do
      ground_product(trajectory, opts, type, key, object, body, timeline)
    end
  rescue
    e in [ArgumentError, KeyError, MatchError] ->
      {:error, {:invalid_event_search, Exception.message(e)}}
  end

  defp ground_product(trajectory, opts, type, key, object, body, timeline, batch \\ nil) do
    assumptions = AccessGeometry.assumptions(timeline, body)
    site = AccessGeometry.site(object, body)
    f = elevation_function(type, object, site, timeline)
    gradient = Orbital.Events.WindowMargins.ground_gradient(object, site, timeline)

    run(
      trajectory,
      f,
      opts,
      type,
      fn samples ->
        elevations = Enum.map(samples, & &1["metadata"]["elevation_deg"])

        assumptions
        |> Map.merge(%{
          minimum_elevation_deg: object.minimum_elevation_deg,
          max_elevation_deg: Enum.max(elevations, fn -> nil end)
        })
        |> Map.merge(
          if key == :ground_station,
            do: %{ground_station_id: object.id},
            else: %{target_id: object.id, target_priority: object.priority}
        )
      end,
      gradient,
      batch,
      {timeline, Access.location(site, object)}
    )
  end

  @doc false
  def ground_function(type, object, body, timeline) do
    elevation_function(type, object, AccessGeometry.site(object, body), timeline)
  end

  defp elevation_function(type, object, site, timeline) do
    Function.new!(
      Atom.to_string(type),
      fn state ->
        with {:ok, elevation} <- AccessGeometry.elevation(state, site, timeline) do
          {:ok, elevation - object.minimum_elevation_deg, nil, %{"elevation_deg" => elevation}}
        end
      end,
      units: "deg",
      value_tolerance: Access.value_tolerance_deg(),
      condition: :nonnegative
    )
  end

  defdelegate eclipse(trajectory, opts), to: Orbital.Events.EventDetectors.Eclipses, as: :detect

  @doc "Point-Sun product for explicit parallel-ray validation cases."
  def eclipse_cylindrical(trajectory, opts) do
    body = Keyword.fetch!(opts, :central_body)
    validate_frame!(trajectory, body)

    sun =
      Orbital.Foundation.Arguments.unit!(Keyword.fetch!(opts, :sun_direction), "sun direction")

    f =
      Function.new!(
        "cylindrical_eclipse",
        fn state ->
          {_, distance, margin} =
            Orbital.Astro.Environment.Shadow.point_sun_cylinder(
              state.position_km,
              sun,
              body.equatorial_radius_km
            )

          {:ok, margin, nil, %{"axis_distance_km" => distance}}
        end,
        units: "km",
        value_tolerance: 1.0e-9,
        condition: :nonpositive
      )

    run(trajectory, f, opts, :eclipse, fn _ ->
      %{
        shadow_model: :cylindrical_central_body_shadow,
        central_body: body.name,
        known_limits: [:cylindrical_shadow, :no_penumbra_model]
      }
    end)
  end

  def crossing(trajectory, opts) do
    kind = Keyword.fetch!(opts, :crossing)
    target = Keyword.fetch!(opts, if(kind == :latitude, do: :latitude_deg, else: :longitude_deg))

    Orbital.Foundation.Arguments.number!(
      target,
      "ground angle",
      if(kind == :latitude, do: -90, else: -180),
      if(kind == :latitude, do: 90, else: 180)
    )

    validate_frame!(trajectory, Keyword.get(opts, :central_body))

    if hd(trajectory.states).frame.center != :earth and
         Keyword.get(opts, :frame, :inertial) == :body_fixed and
         not Keyword.has_key?(opts, :rotation_rate_rad_s) and
         not Keyword.has_key?(opts, :earth_rotation_provider),
       do: raise(ArgumentError, "non-Earth rotation must be explicit")

    {:ok, coordinates} =
      Orbital.Events.EventDetectors.GroundTrackCrossings.search_geometry(opts, trajectory.states)

    angle = target * :math.pi() / 180
    frame = Keyword.get(opts, :frame, :inertial)

    unless kind in [:latitude, :longitude] and frame in [:inertial, :body_fixed],
      do: raise(ArgumentError, "unsupported ground coordinate")

    f =
      Function.new!(
        "ground_#{kind}",
        fn state ->
          with {:ok, lat, lon, provenance} <- coordinates.(state) do
            a = lon * :math.pi() / 180

            value =
              if kind == :latitude,
                do: :math.sin(lat * :math.pi() / 180) - :math.sin(angle),
                else: :math.sin(a - angle)

            {:ok, value, nil, %{"forward" => :math.cos(a - angle) > 0, "rotation" => provenance}}
          end
        end,
        units: "1",
        value_tolerance: 1.0e-12,
        root_filter: fn m -> kind == :latitude or m["forward"] end
      )

    run(
      trajectory,
      f,
      opts,
      if(kind == :latitude, do: :latitude_crossing, else: :longitude_crossing),
      fn samples ->
        rotation_metadata = hd(samples)["metadata"]["rotation"]

        rotation_metadata =
          Map.new(rotation_metadata, fn {key, value} ->
            value = if key == "coordinate_model", do: String.to_existing_atom(value), else: value
            {String.to_existing_atom(key), value}
          end)

        Map.merge(rotation_metadata, %{
          crossing: kind,
          target_deg: target,
          frame: frame,
          crossing_direction: :unknown
        })
      end
    )
  rescue
    e in [ArgumentError, KeyError, MatchError] ->
      {:error, {:invalid_event_search, Exception.message(e)}}
  end

  defp run(trajectory, f, opts, type, details, gradient \\ nil, batch \\ nil, access \\ nil) do
    {source, controls} =
      if batch do
        {batch.source, batch.controls}
      else
        source =
          Source.from_trajectory!(trajectory, interpolation: Source.interpolation(trajectory))

        {source, controls(source, trajectory, opts)}
      end

    search =
      if type in [:ground_station_access, :target_visibility] and
           Map.get(source.provenance, "discontinuities_s", []) == [] do
        {timeline, location} = access

        native =
          cond do
            batch != nil ->
              batch.native

            source.anchors == nil ->
              nil

            true ->
              case Access.ground(
                     Access.prepare(trajectory.states, timeline),
                     [location],
                     controls
                   ) do
                [row] -> row
                nil -> nil
              end
          end

        if native do
          EventSearch.access_report(source, f, controls, elem(location, 2), native)
        else
          EventSearch.ground_search(source, f, controls)
        end
      else
        EventSearch.run(source, [f], controls)
      end

    with {:ok, report} <- search do
      if report["status"] != "complete_under_search_policy" do
        {:error, {:incomplete_event_search, report}}
      else
        [result] = report["results"]
        evidence = Map.drop(report, ["results"])

        metadata = fn item, samples ->
          detail = details.(samples)

          shape =
            cond do
              detail[:coordinate_model] in [:wgs84_geodetic, :ellipsoidal_geodetic] ->
                :geodetic_coordinates

              detail[:site_surface] && detail.site_surface["f"] != 0 ->
                :reference_ellipsoid

              true ->
                :spherical_ground_geometry
            end

          Map.merge(detail, %{
            scenario_id: trajectory.scenario_id,
            sample_count: length(samples),
            interpolation: Source.interpolation(trajectory),
            boundary_refinement: :shared_scalar_bisection,
            event_timing_policy: :bounded_root_on_explicit_state_source,
            event_detector: :shared_event_search,
            validation_level: :analysis,
            confidence:
              if(Map.has_key?(item, "epoch_s"),
                do: :bounded_root_in_interpolated_state,
                else: :estimated_condition_window
              ),
            event_time_tolerance_s: uncertainty(item),
            max_sample_step_s: report["maximum_observed_scan_gap_s"],
            event_search:
              Map.merge(evidence, %{"function" => result["function"], "product" => item}),
            known_limits:
              Enum.reject(
                site_limits(type, shape, detail) ++ Map.get(detail, :known_limits, []),
                &(&1 in [
                    "sample_cadence_limited",
                    "refinement_not_root_solved",
                    :sample_cadence_limited,
                    :refinement_not_root_solved
                  ])
              ) ++
                [:interpolated_state_source, :search_policy_limited, :analysis_only]
          })
        end

        events =
          if f.condition == :none do
            for e <- result["events"] do
              %{
                type: type,
                starts_at: Epoch.new!(e["epoch_s"], source.start.scale),
                metadata:
                  Map.put(
                    metadata.(e, [%{"metadata" => e["metadata"]}]),
                    :crossing_direction,
                    direction(type, e["direction"])
                  )
              }
            end
          else
            {windows, _} =
              Enum.map_reduce(result["condition_windows"], result["scan_samples"], fn w,
                                                                                      remaining ->
                # Windows are ordered and disjoint. Keep a shared endpoint eligible
                # for the next window when an unresolved gap has zero duration.
                remaining = Enum.drop_while(remaining, &(&1["epoch_s"] < w["starts_at_s"]))
                samples = Enum.take_while(remaining, &(&1["epoch_s"] <= w["ends_at_s"]))

                # Reuse accounted observations; never sample after the search context closes.
                samples =
                  if samples == [],
                    do:
                      Enum.filter(
                        result["events"],
                        &(&1["epoch_s"] >= w["starts_at_s"] and &1["epoch_s"] <= w["ends_at_s"])
                      ),
                    else: samples

                {%{
                   type: type,
                   starts_at: Epoch.new!(w["starts_at_s"], source.start.scale),
                   ends_at: Epoch.new!(w["ends_at_s"], source.start.scale),
                   metadata:
                     metadata.(w, samples)
                     |> Map.merge(%{
                       start_boundary: w["start_kind"],
                       end_boundary: w["end_kind"],
                       start_boundary_detail: w["start_boundary"],
                       end_boundary_detail: w["end_boundary"]
                     })
                 }, remaining}
              end)

            windows
          end

        if f.condition == :none do
          {:ok, events}
        else
          g = fn state ->
            with {:ok, v, _, _} <- f.evaluate.(state),
                 do: {:ok, if(f.condition == :nonpositive, do: -v, else: v)}
          end

          samples = fn ->
            scan =
              for %{"epoch_s" => t, "value" => v} <- result["scan_samples"],
                  do: {t, if(f.condition == :nonpositive, do: -v, else: v)}

            {scan,
             %{
               type: type,
               units: f.units,
               metadata: Map.put(details.([]), :scenario_id, trajectory.scenario_id)
             }}
          end

          case batch do
            nil ->
              WindowMargins.annotate(events, trajectory, opts, g, samples, gradient)

            %{config: nil} ->
              {:ok, events}

            _ ->
              {scan, label} = samples.()
              {:ok, {events, g, scan, label, gradient}}
          end
        end
      end
    end
  rescue
    e in [ArgumentError, KeyError, MatchError] ->
      {:error, {:invalid_event_search, Exception.message(e)}}
  end

  def controls(source, trajectory, opts) do
    gaps =
      trajectory.states
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.map(fn [a, b] -> Orbital.Foundation.Epoch.diff(b.epoch, a.epoch) end)

    step =
      max(
        Orbital.Foundation.Epoch.diff(source.stop, source.start) / 9999,
        min(60.0, Enum.max(gaps))
      )

    [
      starts_at: source.start,
      ends_at: source.stop,
      max_check_step_s: step,
      time_tolerance_s: min(Keyword.get(opts, :root_tolerance_s, 0.001), step / 10),
      max_iterations: Keyword.get(opts, :root_max_iterations, 64),
      max_evaluations: 100_000,
      include_samples: true
    ]
  end

  defp direction(:latitude_crossing, "increasing"), do: :northbound
  defp direction(:latitude_crossing, "decreasing"), do: :southbound
  defp direction(:longitude_crossing, "increasing"), do: :eastbound
  defp direction(:longitude_crossing, "decreasing"), do: :westbound
  defp direction(_, "boundary"), do: :boundary
  defp direction(_, _), do: :touching

  defp uncertainty(%{"midpoint_time_bound_s" => bound}), do: bound

  defp uncertainty(window) do
    Enum.map(["start_boundary", "end_boundary"], fn key ->
      Map.get(window[key] || %{}, "midpoint_time_bound_s", 0.0)
    end)
    |> Enum.max()
  end

  defp site_limits(type, shape, %{site_frame: _}),
    do:
      Enum.map(physics_limits(type, shape), fn
        :earth_orientation_source -> :body_orientation_source
        other -> other
      end)

  defp site_limits(type, shape, _), do: physics_limits(type, shape)

  defp validate_frame!(trajectory, body) do
    frame = hd(trajectory.states).frame

    unless frame.orientation in [:j2000, :eme2000] and (body == nil or frame.center == body.name),
      do:
        raise(
          ArgumentError,
          "event geometry requires a body-centered J2000/EME2000 inertial source"
        )
  end
end
