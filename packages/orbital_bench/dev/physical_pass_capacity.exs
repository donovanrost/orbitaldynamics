# Loaded by mix run dev/pass_capacity.exs --physical from orbital_bench.
defmodule PhysicalPassCapacityBench do
  alias Orbital.Astro.{AccessGeometry, FrameTransform}
  alias Orbital.Bench.PhysicalPass, as: Pass
  alias Orbital.Events.EventDetectors.AccessWindows
  alias Orbital.Foundation.{Frame, SurfaceSite, Trajectory, Vector3}
  alias Orbital.Link.{PassCapacity, PassExample}

  def run do
    series = Pass.series()
    {prep_us, table} = measure(fn -> Pass.timeline(series) end)
    exact = %{table | cip: :exact}
    IO.inspect(prep_us, label: "one day preparation µs")
    reference(exact, table)
    fleet(exact, table, prep_us)
  end

  defp reference(exact, table) do
    at = Pass.orbit(0, 0, 0)
    site = Pass.reference_site(exact)
    epoch = Pass.epoch(250)

    [exact_geometry, table_geometry] =
      Enum.map([exact, table], &Pass.geometry(site, at, &1, :nadir_fixed))

    errors =
      for t <- 0..600 do
        a = exact_geometry.(t)
        b = table_geometry.(t)
        {:ok, r} = FrameTransform.prepare(Frame.gcrf(), Frame.itrf(), Pass.epoch(t), exact)
        {:ok, s} = FrameTransform.prepare(Frame.gcrf(), Frame.itrf(), Pass.epoch(t), table)

        displacement =
          Vector3.subtract(
            FrameTransform.position(r, at.(t).position_km),
            FrameTransform.position(s, at.(t).position_km)
          )

        {Vector3.norm(displacement), abs(a.elevation_deg - b.elevation_deg)}
      end

    {positions, elevations} = Enum.unzip(errors)
    true = Enum.max(positions) <= 7.0e-11 and Enum.max(elevations) <= 8.0e-12

    IO.inspect({Enum.max(positions), Enum.max(elevations)},
      label: "reference position km, elevation deg deviations"
    )

    for {attitude, hz, gain, beam} <- [
          {:nadir_fixed, 2.2e9, 6, 80},
          {:station_tracking, 8.2e9, 20, 12}
        ] do
      config =
        PassCapacityBench.declaration(hz, gain, beam) |> PassCapacityBench.with_atmosphere()

      passes =
        for tl <- [exact, table] do
          geometry = Pass.geometry(site, at, tl, attitude)
          sample = geometry.(250)

          for {name, fun} <- [
                {:orientation,
                 fn -> FrameTransform.prepare(Frame.gcrf(), Frame.itrf(), epoch, tl) end},
                {:geometry, fn -> geometry.(250) end},
                {:rf, fn -> PassCapacity.sample(config, sample) end}
              ] do
            {us, _} = measure(fn -> Enum.each(1..200, fn _ -> fun.() end) end)
            IO.inspect({attitude, method(tl), name, us / 200}, label: "kernel µs")
          end

          for step <- [10, 1, 0.05] do
            {us, pass} =
              measure(fn ->
                Pass.build(PassExample.contact(), config, geometry, tl, attitude, step)
              end)

            n = pass["evaluation_count"]

            IO.inspect({attitude, method(tl), step, n, us, us / n, pass["supported_bits"]},
              label: "pass step, samples, µs, µs/sample, bits"
            )

            pass
          end
        end

      [before, after_passes] = passes

      Enum.zip_with(before, after_passes, &Pass.differences/2)
      |> IO.inspect(label: "reference deviations")
    end
  end

  defp fleet(exact, table, prep_us) do
    stations =
      for {{lat, lon}, i} <-
            Enum.with_index([{-55, -75}, {-30, 20}, {0, 115}, {35, -110}, {60, 25}]) do
        SurfaceSite.new!("gs_#{i}", lat, lon, minimum_elevation_deg: 10)
      end

    spacecraft =
      for plane <- 0..3, slot <- 0..5 do
        id = "sc_#{plane}_#{slot}"
        at = Pass.orbit(plane, slot, 65)
        states = for t <- 0..86400//120, do: at.(t)
        {id, at, %Trajectory{scenario_id: id, states: states, assumptions: %{}}}
      end

    {access_before, windows} = measure(fn -> access(exact, spacecraft, stations) end)
    {access_after, paired} = measure(fn -> access(table, spacecraft, stations) end)
    true = length(windows) == length(paired) and windows != []

    max_edge =
      Enum.zip_with(windows, paired, fn {id, site, a, b}, {id2, site2, c, d} ->
        true = {id, site} == {id2, site2}
        max(abs(a - c), abs(b - d))
      end)
      |> Enum.max()

    true = max_edge <= 0.001

    IO.inspect({length(windows), max_edge, access_before, access_after},
      label: "fleet contacts, access delta s, exact/table access µs"
    )

    jobs =
      for {id, at, _} <- spacecraft, site <- stations, into: %{} do
        d =
          PassExample.declaration()
          |> put_in([:spacecraft, :spacecraft_id], id)
          |> put_in([:ground, :ground_station_id], site.id)

        config = PassCapacity.prepare(d, PassExample.policy())

        {{id, site.id},
         {config, Pass.geometry(site, at, exact, :nadir_fixed),
          Pass.geometry(site, at, table, :nadir_fixed)}}
      end

    [before, after_passes] =
      for {tl, access_us, index} <- [{exact, access_before, 1}, {table, access_after, 2}] do
        {capacity_us, results} =
          measure(fn ->
            for {id, site, a, b} <- windows do
              job = Map.fetch!(jobs, {id, site})

              contact = %{
                PassExample.contact()
                | "id" => "contact_#{id}_#{site}_#{round(a * 1_000_000)}",
                  "spacecraft_id" => id,
                  "ground_station_id" => site,
                  "starts_at_s" => a,
                  "ends_at_s" => b
              }

              :timer.tc(fn ->
                Pass.build(contact, elem(job, 0), elem(job, index), tl, :nadir_fixed, 10)
              end)
            end
          end)

        times = Enum.map(results, &elem(&1, 0)) |> Enum.sort()
        total = access_us + capacity_us + if(tl.cip == :exact, do: 0, else: prep_us)

        IO.inspect({method(tl), capacity_us, quantile(times, 0.5), quantile(times, 0.95), total},
          label: "fleet capacity µs, median/p95 µs, total µs"
        )

        Enum.map(results, &elem(&1, 1))
      end

    Enum.zip_with(before, after_passes, &Pass.differences/2)
    |> Enum.reduce(fn a, b -> Map.merge(a, b, fn _, x, y -> max(x, y) end) end)
    |> IO.inspect(label: "maximum fleet deviations")
  end

  defp access(tl, spacecraft, stations) do
    Enum.flat_map(spacecraft, fn {id, _, trajectory} ->
      {:ok, samples} = AccessGeometry.prepare_samples(tl, trajectory.states)

      for site <- stations, event <- windows(trajectory, site, samples) do
        {id, site.id, Pass.offset(event.starts_at), Pass.offset(event.ends_at)}
      end
    end)
  end

  defp windows(trajectory, site, samples) do
    {:ok, events} =
      AccessWindows.detect(trajectory,
        ground_station: site,
        earth_orientation: samples,
        boundary_refinement: :bracketed_bisection
      )

    events
  end

  defp method(%{cip: :exact}), do: :exact
  defp method(_), do: :table
  defp quantile(sorted, p), do: Enum.at(sorted, ceil(length(sorted) * p) - 1)

  defp measure(fun) do
    fun.()
    Enum.map(1..5, fn _ -> :timer.tc(fun) end) |> Enum.sort_by(&elem(&1, 0)) |> Enum.at(2)
  end
end
