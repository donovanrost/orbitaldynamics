# Run from orbital_evidence with mix run ../orbital_bench/dev/sampled_boundary_comparison.exs
alias Orbital.Astro.{
  Scenario,
  ForceModels.AtmosphericDrag,
  Propagators.J2Drag,
  Propagators.Numerical
}

alias Numerical.{DOP853, Gravity}
alias Orbital.Evidence.ExternalTruth.OrekitLeoCase

alias Orbital.Events.EventDetectors.{
  Eclipses,
  AccessWindows,
  TargetVisibility,
  GroundTrackCrossings
}

alias Orbital.Events.Events.Products

alias Orbital.Foundation.{
  CentralBody,
  Ellipsoid,
  Epoch,
  Frame,
  Spacecraft,
  StateVector,
  SurfaceSite
}

defmodule BoundaryComparison do
  def boundaries(events) do
    Enum.flat_map(events, fn event ->
      if Map.has_key?(event, :ends_at) do
        for {epoch, key} <- [
              {event.starts_at, :start_boundary_detail},
              {event.ends_at, :end_boundary_detail}
            ],
            detail = event.metadata[key],
            detail.interpolation != :clipped_to_sample do
          {detail.boundary, Epoch.to_seconds(epoch), detail}
        end
      else
        [
          {event.metadata.crossing_direction, Epoch.to_seconds(event.starts_at),
           event.metadata.timing_boundary}
        ]
      end
    end)
  end

  def errors(rows, truth) do
    actual = Enum.map(rows, &elem(&1, 1))
    true = length(actual) == length(truth)
    stats(Enum.zip_with(actual, truth, &abs(&1 - &2)))
  end

  def stats(residuals) do
    %{
      peak_us: Enum.max(residuals) * 1.0e6,
      rms_us: :math.sqrt(Enum.sum(Enum.map(residuals, &(&1 * &1))) / length(residuals)) * 1.0e6
    }
  end

  # Replay each sign-changing grid cell separately: the Products report also
  # counts window-classification midpoints in its non-scan evaluations.
  def root_counts(tr, name, body, station, reference_rows, tolerance) do
    alias Orbital.Events.{BoundaryRoot, EventSearch.Source}
    alias Orbital.Astro.AccessGeometry
    source = Source.from_trajectory!(tr, interpolation: Source.interpolation(tr))
    site = AccessGeometry.site(station, body)
    {:ok, timeline} = AccessGeometry.for_states(:synthetic, tr.states)

    margin = fn t ->
      {:ok, state} = source.sampler.(t)

      case name do
        "eclipse" ->
          {x, y, z} = state.position_km
          {:ok, max(x, :math.sqrt(y * y + z * z) - body.equatorial_radius_km)}

        "access" ->
          with {:ok, elevation} <- AccessGeometry.elevation(state, site, timeline),
               do: {:ok, elevation - station.minimum_elevation_deg}
      end
    end

    for {_, _, detail} <- reference_rows do
      a = detail.before_epoch_s
      b = detail.after_epoch_s
      {:ok, ga} = margin.(a)
      {:ok, gb} = margin.(b)

      {:ok, _, _, _, _, _, count} =
        BoundaryRoot.chandrupatla(margin, {a, ga}, {b, gb}, %{
          root_tolerance_s: tolerance,
          root_max_iterations: 64
        })

      %{bisection: bisection_count(margin, a, b, ga, tolerance, 1), chandrupatla: count}
    end
  end

  defp bisection_count(f, a, b, ga, tolerance, count) do
    mid = a + (b - a) / 2
    {:ok, gm} = f.(mid)

    cond do
      gm == 0 or b - a <= tolerance -> count
      ga < 0 != gm < 0 -> bisection_count(f, a, mid, ga, tolerance, count + 1)
      true -> bisection_count(f, mid, b, gm, tolerance, count + 1)
    end
  end

  def measure(call) do
    {:ok, _} = call.()
    {us, {:ok, events}} = Enum.min_by(for(_ <- 1..7, do: :timer.tc(call)), &elem(&1, 0))
    {us, events}
  end
end

body = CentralBody.earth()
body = %{body | reference_ellipsoid: Ellipsoid.sphere(body.equatorial_radius_km)}

state =
  StateVector.new!(
    {7000.0, 0.0, 0.0},
    {0.0, 4.68721425101214, 5.913792592089408},
    Epoch.new!(0.0, :tdb),
    Frame.earth_inertial_j2000()
  )

craft = Spacecraft.new!(:sat, 120.0, area_m2: 4.0, drag_coefficient: 2.2)

scenario =
  Scenario.new!(:comparison, craft, state,
    central_body: body,
    duration_s: 21600.0,
    output_step_s: 10
  )

site = SurfaceSite.new!(:site, 0, -60, minimum_elevation_deg: 5)

truth =
  Path.join(OrekitLeoCase.bundle_path(), "reference-output.json")
  |> File.read!()
  |> JSON.decode!()
  |> Map.fetch!("events")

{:ok, sampled} = J2Drag.propagate(scenario, max_step_s: 10)

{:ok, dense} =
  Numerical.propagate(
    %{scenario | output_step_s: 60},
    [{Gravity, [degree: 2]}, {AtmosphericDrag, []}],
    {DOP853,
     [retain_steps: 2000, abs_position_km: 1.0e-10, abs_velocity_km_s: 1.0e-13, rel: 1.0e-14]}
  )

{:ok, fine} = J2Drag.propagate(%{scenario | output_step_s: 1}, max_step_s: 1)

for {name, detector, opts} <- [
      {"eclipse", &Eclipses.detect_cylindrical/2, [central_body: body, sun_direction: {1, 0, 0}]},
      {"access", &AccessWindows.detect/2,
       [central_body: body, ground_station: site, earth_orientation: :synthetic]},
      {"visibility", &TargetVisibility.detect/2,
       [central_body: body, target: site, earth_orientation: :synthetic]},
      {"latitude", &GroundTrackCrossings.detect/2, [crossing: :latitude, latitude_deg: 20.0]}
    ] do
  fine_times =
    for chunk <- Enum.chunk_every(fine.states, 7201, 7200, :discard),
        {:ok, events} =
          detector.(%{fine | states: chunk}, [root_tolerance_s: 1.0e-10] ++ opts),
        {_, epoch, _} <- BoundaryComparison.boundaries(events),
        do: epoch

  for {source, tr} <- [hermite: sampled, dense: dense] do
    {:ok, tight_events} = detector.(tr, [root_tolerance_s: 1.0e-10] ++ opts)
    reference_rows = BoundaryComparison.boundaries(tight_events)
    reference_times = Enum.map(reference_rows, &elem(&1, 1))

    modes =
      if name == "access",
        do: [:linear_sample_crossing, :bracketed_root, :bracketed_bisection],
        else: [:linear_sample_crossing, :bracketed_root]

    for mode <- modes do
      options = if mode == :bracketed_bisection, do: [root_tolerance_s: 1.0e-6], else: []

      {us, events} =
        BoundaryComparison.measure(fn ->
          detector.(tr, [boundary_refinement: mode] ++ options ++ opts)
        end)

      rows = BoundaryComparison.boundaries(events)
      true = Enum.map(rows, &elem(&1, 0)) == Enum.map(reference_rows, &elem(&1, 0))

      orekit =
        if truth[name],
          do:
            Orbital.Evidence.EventComparison.Leo.benchmark(name, truth[name], events)
            |> Enum.map(& &1["absolute_error_s"])
            |> BoundaryComparison.stats()

      IO.inspect(
        %{
          detector: name,
          source: source,
          mode: mode,
          best_of_7_us: us,
          boundaries: length(rows),
          evaluations: Enum.map(rows, &elem(&1, 2)[:root_function_evaluations]),
          iterations: Enum.map(rows, &elem(&1, 2)[:root_iterations]),
          vs_tight: BoundaryComparison.errors(rows, reference_times),
          vs_1s: BoundaryComparison.errors(rows, fine_times),
          vs_orekit: orekit
        },
        limit: :infinity
      )
    end

    if name in ["access", "eclipse"] do
      product = if name == "access", do: &Products.access/2, else: &Products.eclipse_cylindrical/2

      for tol <- [0.001, 1.0e-6] do
        {us, [event | _]} =
          BoundaryComparison.measure(fn -> product.(tr, [root_tolerance_s: tol] ++ opts) end)

        report = event.metadata.event_search
        extra = report["function_evaluation_count"] - report["scan_epoch_count"]

        IO.inspect(%{
          shared_search: name,
          source: source,
          tolerance_s: tol,
          best_of_7_us: us,
          non_scan_evaluations: extra,
          non_scan_per_boundary: extra / length(reference_rows),
          root_evaluations:
            BoundaryComparison.root_counts(tr, name, body, site, reference_rows, tol)
        })
      end
    end
  end
end
