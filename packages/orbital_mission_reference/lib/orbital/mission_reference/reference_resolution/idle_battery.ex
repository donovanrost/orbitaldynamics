defmodule Orbital.MissionReference.ReferenceResolution.IdleBattery do
  @moduledoc """
  Conservative battery reserve on idle and booked reference trajectories.

  Each replay step freezes power at its midpoint. Eroding a fully lit run by
  the largest measured midpoint distance ensures every credited instant has
  a lit midpoint on every replay grid. Within each motion phase the load and
  fixed-pose generation floor apply to the same midpoint. Signed stored power
  and clipping to battery capacity are monotone, so chronological integration
  of this lower input bounds even a replay that first fills and then drains.
  Canonical terminal slews evaluate a closed-form quaternion on a clamped
  phase clock, so they need no pointing provider and receive zero generation.
  """
  alias Orbital.Foundation.{Frame, Vector3}
  alias Orbital.MissionReference.ReferenceResolution.RefinedScreen
  alias Orbital.Astro.Environment.CachedEnvironment
  alias Orbital.MissionAnalysis.Resource.{Battery, DataStorage, Generation.SolarArray}

  @roundoff 64 * 2.220446049250313e-16

  def certify(
        %{
          module: Battery,
          boundary_status: :complete,
          session: %Battery.Session{storage: :energy, generation_module: SolarArray} = session
        },
        asset,
        segments,
        grids,
        policy,
        state_at,
        %{idle_battery_source: {state_at, refinement}}
      ) do
    start = Orbital.Foundation.Epoch.to_seconds(policy.horizon.start)
    stop = Orbital.Foundation.Epoch.to_seconds(policy.horizon.stop)
    config = session.configuration
    solar = session.generation_session
    lookup = refinement.path_state

    with true <-
           is_function(lookup, 3) and Function.info(lookup, :module) == {:module, RefinedScreen},
         true <- is_nil(policy.assets[asset.id][:saved_motion]),
         true <-
           Enum.all?(
             ~w(initial_wh capacity_wh reserve_wh discharge_efficiency charge_efficiency),
             &is_number(config[&1])
           ),
         {:ok, erosion} <- grid_erosion(grids, start, stop),
         {:ok, load} <- maximum_load(segments, config, :idle),
         true <-
           session.known_parameters and
             (is_nil(session.discharge_limit) or load <= session.discharge_limit),
         {:ok, {first, last, far, boxes, peak_generation}} <-
           solar_envelope(solar, lookup, refinement, asset, start, stop) do
      hours = (stop - start) / 3600
      discharge = load * hours / config["discharge_efficiency"]
      # At most max_intervals updates, with clipped state in [0, capacity].
      # Pad the analytical envelope for roundoff in the sampled reference replay.
      slack =
        @roundoff *
          (policy.resources.max_intervals_per_asset + 2 * length(boxes) + 2 * length(segments) + 1) *
          (1 + config["capacity_wh"] + discharge + peak_generation * hours)

      base = %{
        "method" => "solar_lower_bound_idle_reserve",
        "starts_at_s" => start,
        "ends_at_s" => stop,
        "maximum_load_w" => load,
        "maximum_generation_w" => peak_generation,
        "upper_energy_wh" =>
          min(
            config["capacity_wh"],
            config["initial_wh"] +
              peak_generation * hours * config["charge_efficiency"] + slack
          ),
        "maximum_unserved_wh" => 0.0,
        "roundoff_allowance_wh" => slack,
        "midpoint_erosion_s" => erosion,
        "cell_count" => length(boxes),
        "bus_efficiency" => solar.bus_efficiency || :null,
        "array_input_limit_w" => solar.input_limit || :null
      }

      zero = config["initial_wh"] - discharge

      {lowest, epoch, ending, lit_seconds, phases} =
        if zero - slack > config["reserve_wh"] do
          {zero, stop, zero, 0.0, []}
        else
          shadow = SolarArray.shadow_envelope(solar, first, last, far)
          runs = sunlight_runs(boxes, shadow, start, stop, erosion)
          lower_trajectory(segments, runs, session, {first, last, far}, start)
        end

      if lowest - slack > config["reserve_wh"] do
        Map.merge(base, %{
          "lower_energy_wh" => lowest - slack,
          "lower_reserve_margin_wh" => lowest - slack - config["reserve_wh"],
          "minimum_at_s" => epoch,
          "end_lower_energy_wh" => ending - slack,
          "credited_sunlight_s" => lit_seconds,
          "phase_bounds" => phases,
          "assumptions" =>
            "Anchor motion balls enclose the replay sampler. Moving phases and possible penumbra receive zero generation. Stored energy is clipped at capacity."
        })
      end
    else
      _ -> nil
    end
  end

  # A battery certificate on this same grid establishes the idle motion and
  # state-source coverage. The recorder then needs only a bound on writes.
  def certify(
        %{module: DataStorage, boundary_status: :complete, session: recorder},
        _asset,
        segments,
        _grids,
        policy,
        _state_at,
        cache
      ) do
    with {:ok, peak} <- storage_write_bound(segments, recorder),
         start = Orbital.Foundation.Epoch.to_seconds(policy.horizon.start),
         stop = Orbital.Foundation.Epoch.to_seconds(policy.horizon.stop),
         generated = peak * (stop - start),
         padding =
           @roundoff * (policy.resources.max_intervals_per_asset + 1) *
             (1 + recorder.capacity + generated),
         upper = recorder.initial + generated + padding,
         true <- upper < recorder.capacity - recorder.reserve,
         true <- Map.get(cache, :idle_energy_certified, false) do
      %{
        "method" => "zero_downlink_idle_storage_bound",
        "starts_at_s" => start,
        "ends_at_s" => stop,
        "maximum_write_bit_s" => peak,
        "upper_stored_bit" => upper,
        "roundoff_allowance_bit" => padding,
        "lower_headroom_above_reserve_bit" => recorder.capacity - recorder.reserve - upper
      }
    else
      _ -> nil
    end
  end

  def certify(_, _, _, _, _, _, _), do: nil

  defp solar_envelope(solar, lookup, refinement, asset, start, stop) do
    with false <- is_map_key(solar, :shadow),
         true <- solar.input_limit != :null,
         %{environment_provider: CachedEnvironment} = scene <- solar.scene,
         {a, b} <- solar.coverage,
         true <- a <= start and b >= stop,
         {first, last} <- sun_chord(scene, asset, start, stop),
         {minimum_range, maximum_range}
         when is_number(minimum_range) and minimum_range > 0 and
                is_number(maximum_range) and maximum_range >= minimum_range <- solar.range_bounds,
         boxes = lookup.(refinement.state_at, scene, {:centered_cells, asset.id}),
         {:ok, far} <- geometry_envelope(boxes, solar, start, stop),
         {:ok, peak_generation} <- maximum_generation(solar, far) do
      {:ok, {first, last, far, boxes, peak_generation}}
    else
      _ ->
        if is_map_key(solar, :electrical),
          do: Orbital.MissionAnalysis.Budget.count_stage("electrical_bound_declined")

        :unknown
    end
  end

  # The mesh discards uniform ticks indistinguishable from a mandatory edge.
  # The edge replaces that tick within a few ulps. Leave an absolute epoch
  # guard on either side, and require well-resolved ticks in the mesh check.
  def prepare_route(asset, policy, refinement, cache) do
    start = Orbital.Foundation.Epoch.to_seconds(policy.horizon.start)
    stop = Orbital.Foundation.Epoch.to_seconds(policy.horizon.stop)

    with %{prepared: prepared} <- cache.resource,
         [
           %{
             module: Battery,
             session:
               %Battery.Session{
                 storage: :energy,
                 known_parameters: true,
                 generation_module: SolarArray
               } = session
           }
         ] <- prepared[asset.id],
         solar = session.generation_session,
         {:ok, {first, last, far, boxes, peak}} <-
           solar_envelope(solar, refinement.path_state, refinement, asset, start, stop) do
      guard = @roundoff * (1 + max(abs(start), abs(stop)))
      erosion = Enum.max(policy.resources.sample_steps_s) / 2 + guard
      shadow = SolarArray.shadow_envelope(solar, first, last, far)

      %{
        # The envelope certifies coverage, exterior positions and peak power
        # for the immutable anchor sampler, including every refinement midpoint.
        solar_batch:
          Function.info(refinement.state_at, :module) ==
            {:module, Orbital.MissionReference.AnchorSampler} and
            elem(solar.range_bounds, 0) - far - (solar.solar_radius || 0) >
              far + solar.scene.body.equatorial_radius_km,
        runs: sunlight_runs(boxes, shadow, start, stop, erosion),
        chord: {first, last, far},
        peak: peak,
        guard: guard,
        erosion: erosion,
        cells: length(boxes)
      }
    else
      _ -> nil
    end
  end

  def route(
        %Battery.Session{generation_session: %{electrical: %{bound_peak: peak}} = solar},
        _,
        _,
        _
      )
      when peak == :unknown or is_map_key(solar, :drives) or is_map_key(solar, :shadow), do: nil

  def route(%Battery.Session{storage: :equivalent_circuit}, _, _, _), do: nil

  def route(%Battery.Session{storage: :energy} = session, segments, prepared, policy) do
    c = session.configuration
    start = Orbital.Foundation.Epoch.to_seconds(policy.horizon.start)
    hours = (Orbital.Foundation.Epoch.to_seconds(policy.horizon.stop) - start) / 3600

    with {:ok, load} <- maximum_load(segments, c, :route),
         true <- is_nil(session.discharge_limit) or load <= session.discharge_limit do
      slack =
        @roundoff *
          (policy.resources.max_intervals_per_asset + 2 * prepared.cells + 2 * length(segments) +
             1) *
          (1 + c["capacity_wh"] + hours * (load / c["discharge_efficiency"] + prepared.peak))

      phases =
        Enum.zip_with(phase_inputs(segments, session, prepared.chord), segments, fn phase, seg ->
          Map.merge(phase, %{"scope" => seg.scope, "mode" => seg.mode["name"]})
        end)

      case route_certificate(session, phases, prepared, start, slack) do
        nil ->
          {:refine,
           fn transfers ->
             refined =
               Enum.zip_with(phases, transfers, fn
                 phase, nil ->
                   phase

                 phase, samples ->
                   phase
                   |> Map.put(:transfers, samples)
                   |> Map.put("method", "sampled_phase_transfer")
               end)

             route_certificate(session, refined, prepared, start, slack)
           end}

        proof ->
          proof
      end
    else
      _ -> nil
    end
  end

  defp route_certificate(session, phases, prepared, start, slack) do
    c = session.configuration

    {rows, {low, epoch, ending, lit}} =
      Battery.phase_bounds(session, phases, prepared.runs, start, c["initial_wh"])

    if low - slack > c["reserve_wh"] do
      rows =
        for row <- rows do
          Enum.reduce(
            ~w(start_lower_energy_wh lower_energy_wh end_lower_energy_wh),
            row,
            fn field, acc -> Map.update!(acc, field, &(&1 - slack)) end
          )
        end

      %{
        "method" => "phase_energy_lower_bound",
        "lower_energy_wh" => low - slack,
        "minimum_at_s" => epoch,
        "end_lower_energy_wh" => ending - slack,
        "credited_sunlight_s" => lit,
        "roundoff_allowance_wh" => slack,
        "midpoint_erosion_s" => prepared.erosion,
        "phase_bounds" => rows
      }
    end
  end

  defp storage_write_bound(segments, recorder) do
    Enum.reduce_while(segments, {:ok, 0}, fn segment, {:ok, peak} ->
      params = segment.mode["parameters"] || %{}
      generation = params["data_rate_bit_s"]
      tx = Map.get(params, "downlink_rate_cap_bit_s", 0)

      if segment.scope == "terminal" and segment.phase in ["hold", "settle"] and
           is_number(generation) and generation >= 0 and generation <= 1.0e15 and
           is_number(tx) and tx >= 0 and tx <= 1.0e15 and
           Map.get(params, "delivery_rate_bit_s", 0) == 0 do
        write = generation + Map.get(recorder.phase, segment.phase, 0)
        if write <= recorder.write, do: {:cont, {:ok, max(write, peak)}}, else: {:halt, :unknown}
      else
        {:halt, :unknown}
      end
    end)
  end

  defp sunlight_runs(boxes, shadow, start, stop, erosion) do
    boxes
    |> Enum.reduce([], fn {a, b, center, reach}, runs ->
      lo = max(a, start)
      hi = min(b, stop)

      if hi > lo and SolarArray.fully_lit?({center, reach}, shadow) do
        case runs do
          [{left, ^lo} | rest] -> [{left, hi} | rest]
          _ -> [{lo, hi} | runs]
        end
      else
        runs
      end
    end)
    |> Enum.reverse()
    |> Enum.flat_map(fn {a, b} ->
      if a + erosion < b - erosion, do: [{a + erosion, b - erosion}], else: []
    end)
  end

  defp lower_trajectory(segments, runs, session, chord, start) do
    phases = phase_inputs(segments, session, chord)
    {low, epoch, ending, lit} = Battery.reserve_bound(session, phases, runs, start)
    {low, epoch, ending, lit, phases}
  end

  defp phase_inputs(segments, session, {first, last, far}) do
    Enum.map(segments, fn seg ->
      {origin, phase} =
        case seg.replay_identity do
          {:motion, origin, phase, _} -> {origin, phase}
          {:activity, _, _} -> {nil, nil}
        end

      load =
        seg.mode["parameters"]["power_load_w"] +
          session.configuration["phase_load_w"][seg.phase]

      # Only credit an interval within the original phase clock. Rounded end
      # times can extend the first or last resource segment to a horizon edge.
      stationary =
        phase["angular_velocity_inertial_deg_s"] == [0, 0, 0] and
          phase["angular_acceleration_inertial_deg_s2"] == [0, 0, 0] and
          seg.start >= origin + phase["starts_after_s"] and
          seg.stop <= origin + phase["ends_after_s"]

      pose =
        if stationary do
          SolarArray.fixed_pose_bound(
            session.generation_session,
            phase["quaternion_wxyz"],
            first,
            last,
            far
          )
        else
          %{"minimum_lit_generation_w" => 0.0}
        end

      if pose == :unknown,
        do: raise(ArgumentError, "fixed-pose bound requires a validated solar envelope")

      Map.merge(pose, %{
        "phase" => seg.phase,
        "starts_at_s" => seg.start,
        "ends_at_s" => seg.stop,
        "load_w" => load
      })
    end)
  end

  defp maximum_load(segments, c, kind) do
    Enum.reduce_while(segments, {:ok, 0.0}, fn seg, {:ok, prev} ->
      mode = get_in(seg.mode, ["parameters", "power_load_w"])
      phase = c["phase_load_w"][seg.phase]

      if (((seg.scope == "terminal" or kind == :route) and original_phase?(seg.replay_identity)) or
            (kind == :route and seg.phase == "activity" and
               match?({:activity, _, _}, seg.replay_identity))) and
           is_number(mode) and
           mode >= 0 and mode <= 1.0e12 and is_number(phase),
         do: {:cont, {:ok, max(prev, mode + phase)}},
         else: {:halt, :unknown}
    end)
  end

  # Motion.phase_clock follows the original phase when replaying a remap.
  # Its rates and quaternion may differ from the enclosing phase's fields.
  defp original_phase?({:motion, _, phase, _}), do: is_nil(phase["source_phase"])
  defp original_phase?(_), do: false

  defp maximum_generation(%{electrical: _} = s, far), do: SolarArray.electrical_peak(s, far)

  defp maximum_generation(s, far) do
    with true <- is_number(s.irradiance) and is_number(s.bus_efficiency) and not s.unknown_panels,
         {:ok, irradiance} <- peak_flux(s, far) do
      peak = Enum.sum_by(s.panels, &(irradiance * &1.effective_area * s.bus_efficiency))
      if peak * (1 + @roundoff) < 1.0e12, do: {:ok, peak}, else: :unknown
    end
  end

  defp peak_flux(%{reference_distance: nil, irradiance: flux}, _), do: {:ok, flux}

  defp peak_flux(%{range_bounds: {minimum, _}} = s, far)
       when is_number(minimum) and minimum > far do
    # Triangle inequality bounds the topocentric distance throughout every box.
    ratio = s.reference_distance / (minimum - far)
    {:ok, s.irradiance * ratio * ratio}
  end

  defp peak_flux(_, _), do: :unknown

  defp grid_erosion(grids, start, stop) do
    Enum.reduce_while(grids, {:ok, 0.0}, fn
      {_, {:ok, intervals}}, {:ok, bound} ->
        result =
          Enum.reduce_while(intervals, {start, bound}, fn {_, a, b}, {previous, half} ->
            mid = a + (b - a) / 2

            if a == previous and a < mid and mid < b,
              do: {:cont, {b, max(half, max(mid - a, b - mid))}},
              else: {:halt, :unknown}
          end)

        case result do
          {^stop, half} -> {:cont, {:ok, half}}
          _ -> {:halt, :unknown}
        end

      _, _ ->
        {:halt, :unknown}
    end)
    |> case do
      {:ok, half} -> {:ok, half + @roundoff * (1 + max(abs(start), abs(stop)))}
      other -> other
    end
  end

  defp sun_chord(
         %{environment_config: %{body: "earth", time_scale: "utc"}} = scene,
         asset,
         start,
         stop
       ) do
    first = hd(asset.trajectory.states)

    if Frame.compatible?(scene.frame, Frame.earth_inertial_j2000()) and
         Frame.compatible?(scene.frame, first.frame) and scene.time_scale == :utc and
         first.epoch.scale == :utc do
      scene.environment_config.samples
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.find_value(fn [a, b] ->
        if a.seconds_since_j2000 <= start and b.seconds_since_j2000 >= stop and
             Vector3.dot(a.sun_position_km, b.sun_position_km) > 0,
           do: {a.sun_position_km, b.sun_position_km}
      end)
    end
  end

  defp sun_chord(_, _, _, _), do: nil

  defp geometry_envelope(boxes, solar, start, stop) do
    radius = solar.scene.body.equatorial_radius_km
    # Prove finite-Sun geometry has a well-defined depth order at every midpoint.
    boxes
    |> Enum.reduce_while({start, 0}, fn
      {a, b, _, _}, {t, _} = acc when b <= t or a >= stop ->
        {:cont, acc}

      {a, b, c, d}, {t, peak} when is_tuple(c) and a <= t ->
        r = Vector3.norm(c)
        far = r + d

        if r - d > radius + 1.0e-6 and resolved_solar_geometry?(solar, far, radius),
          do: {:cont, {min(b, stop), max(peak, far)}},
          else: {:halt, nil}

      _, _ ->
        {:halt, nil}
    end)
    |> case do
      {through, peak} when through == stop -> {:ok, peak}
      _ -> :unknown
    end
  end

  defp resolved_solar_geometry?(%{shadow_model: "cylindrical_point_sun"}, _, _), do: true

  defp resolved_solar_geometry?(solar, far, radius) do
    {minimum, maximum} = solar.range_bounds
    guard = 1.0e-5 + @roundoff * (maximum + far + solar.solar_radius + radius)
    # The apparent-disk overlap formula squares the angular source radius.
    # Leave extremely small disks to the numerical evaluator.
    solar.solar_radius / (maximum + far) > 1.0e-12 and
      minimum - far - solar.solar_radius > far + radius + guard
  end
end
