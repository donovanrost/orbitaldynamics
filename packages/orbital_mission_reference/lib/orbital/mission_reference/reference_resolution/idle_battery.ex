defmodule Orbital.MissionReference.ReferenceResolution.IdleBattery do
  @moduledoc "Zero-generation idle reserve bound: a battery that cannot dip below its reserve needs no sampled replay."
  alias Orbital.Foundation.{Frame, Vector3}
  alias Orbital.MissionReference.ReferenceResolution.RefinedScreen
  alias Orbital.Astro.Environment.CachedEnvironment
  alias Orbital.MissionAnalysis.Resource.{Battery, DataStorage, Generation.SolarArray}

  @roundoff 64 * 2.220446049250313e-16

  def certify(
        %{
          module: Battery,
          boundary_status: :complete,
          session: %Battery.Session{generation_module: SolarArray} = session
        },
        asset,
        segments,
        grids,
        policy,
        state_at,
        %{idle_battery_source: {state_at, refinement}}
      ) do
    start = policy.horizon.start.seconds_since_j2000
    stop = policy.horizon.stop.seconds_since_j2000
    config = session.configuration
    solar = session.generation_session
    lookup = refinement.limb_lookup

    with true <-
           is_function(lookup, 3) and Function.info(lookup, :module) == {:module, RefinedScreen},
         true <- is_nil(policy.assets[asset.id][:saved_motion]),
         true <-
           Enum.all?(
             ~w(initial_wh capacity_wh reserve_wh discharge_efficiency charge_efficiency),
             &is_number(config[&1])
           ),
         true <- valid_grids?(grids, start, stop),
         {:ok, load} <- maximum_load(segments, config),
         true <-
           session.known_parameters and
             (is_nil(session.discharge_limit) or load <= session.discharge_limit),
         true <- solar.input_limit != :null,
         %{environment_provider: CachedEnvironment} = scene <- solar.scene,
         {a, b} <- solar.coverage,
         true <- a <= start and b >= stop,
         true <- valid_environment?(scene, asset, start, stop),
         boxes = lookup.(refinement.state_at, scene, asset.id),
         {:ok, far} <- geometry_envelope(boxes, solar, start, stop),
         {:ok, peak_generation} <- maximum_generation(solar, far) do
      hours = (stop - start) / 3600
      discharge = load * hours / config["discharge_efficiency"]
      # At most max_intervals updates, with clipped state in [0, capacity].
      # Pad the analytical envelope for roundoff in the sampled reference replay.
      slack =
        @roundoff * (policy.resources.max_intervals_per_asset + 1) *
          (1 + config["capacity_wh"] + discharge + peak_generation * hours)

      lower = config["initial_wh"] - discharge - slack

      if lower > config["reserve_wh"] do
        %{
          "method" => "zero_generation_idle_reserve_bound",
          "starts_at_s" => start,
          "ends_at_s" => stop,
          "maximum_load_w" => load,
          "maximum_generation_w" => peak_generation,
          "lower_energy_wh" => lower,
          "upper_energy_wh" =>
            min(
              config["capacity_wh"],
              config["initial_wh"] + peak_generation * hours * config["charge_efficiency"] + slack
            ),
          "lower_reserve_margin_wh" => lower - config["reserve_wh"],
          "maximum_unserved_wh" => 0.0,
          "roundoff_allowance_wh" => slack
        }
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
         start = policy.horizon.start.seconds_since_j2000,
         stop = policy.horizon.stop.seconds_since_j2000,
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

  defp storage_write_bound(segments, recorder) do
    Enum.reduce_while(segments, {:ok, 0}, fn segment, {:ok, peak} ->
      params = segment.mode["parameters"] || %{}
      generation = params["data_rate_bit_s"]
      tx = Map.get(params, "downlink_rate_cap_bit_s", 0)

      if segment.scope == "terminal" and segment.phase in ["hold", "settle"] and
           is_number(generation) and generation >= 0 and generation <= 1.0e15 and
           is_number(tx) and tx >= 0 and tx <= 1.0e15 do
        write = generation + Map.get(recorder.phase, segment.phase, 0)
        if write <= recorder.write, do: {:cont, {:ok, max(write, peak)}}, else: {:halt, :unknown}
      else
        {:halt, :unknown}
      end
    end)
  end

  defp maximum_load(segments, c) do
    Enum.reduce_while(segments, {:ok, 0.0}, fn seg, {:ok, prev} ->
      mode = get_in(seg.mode, ["parameters", "power_load_w"])
      phase = c["phase_load_w"][seg.phase]

      if seg.scope == "terminal" and seg.phase in ["hold", "settle"] and is_number(mode) and
           mode >= 0 and mode <= 1.0e12 and is_number(phase),
         do: {:cont, {:ok, max(prev, mode + phase)}},
         else: {:halt, :unknown}
    end)
  end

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

  defp valid_grids?(grids, start, stop) do
    Enum.all?(grids, fn
      {_, {:ok, intervals}} ->
        Enum.reduce_while(intervals, start, fn {_, a, b}, previous ->
          mid = a + (b - a) / 2
          if a == previous and a < mid and mid < b, do: {:cont, b}, else: {:halt, nil}
        end) == stop

      _ ->
        false
    end)
  end

  defp valid_environment?(
         %{environment_config: %{body: "earth", time_scale: "utc"}} = scene,
         asset,
         start,
         stop
       ) do
    first = hd(asset.trajectory.states)

    Frame.compatible?(scene.frame, Frame.earth_inertial_j2000()) and
      Frame.compatible?(scene.frame, first.frame) and scene.time_scale == :utc and
      first.epoch.scale == :utc and
      Enum.any?(Enum.chunk_every(scene.environment_config.samples, 2, 1, :discard), fn [a, b] ->
        a.seconds_since_j2000 <= start and b.seconds_since_j2000 >= stop and
          Vector3.dot(a.sun_position_km, b.sun_position_km) > 0
      end)
  end

  defp valid_environment?(_, _, _, _), do: false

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
