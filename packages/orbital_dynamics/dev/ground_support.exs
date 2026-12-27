Code.require_file("optical_support.exs", __DIR__)

defmodule GroundBench do
  alias Orbital.Astro.{Topocentric, FrameTransform, EarthOrientation.Timeline}
  alias Orbital.Foundation.{Epoch, Frame, CentralBody, SurfaceSite}
  alias Orbital.Events.Crosslink, as: C
  alias Orbital.Link.Optical, as: O
  alias Orbital.Contacts.Network, as: N
  @day 86400
  def model(direction, altitude, sigma \\ 0, law \\ :weak) do
    tx = %{power_w: 0.1, beam: {:gaussian, 15.0e-6}, efficiencies: %{optics: 0.7}}

    rx = %{
      diameter_m: 0.1,
      obscuration: 0,
      efficiencies: %{optics: 0.7},
      signal_efficiencies: %{},
      fov_rad: 0.001,
      filter_nm: 1,
      bodies: %{}
    }

    link = %{
      wavelength_m: 1.55e-6,
      bias_rad: 0,
      sigma_rad: sigma,
      compensation: {:tracking, 0.001, 0}
    }

    link =
      if direction,
        do:
          Map.put(link, :channel,
            direction: direction,
            scintillation: law,
            altitude_m: altitude
          ),
        else: link

    modes =
      for rate <- [1.0e9, 10.0e9],
          do: %{
            channel_bps: rate,
            net_fraction: 0.8,
            quantum_efficiency: 0.8,
            ber: 1.0e-9,
            implementation_db: 4,
            coding_db: 0,
            detector: :homodyne_bpsk
          }

    O.prepare(tx, rx, link, modes, %{margin_db: 1, jitter: {:fade, 0.01}})
  end

  defp sites do
    for i <- 0..9, into: %{} do
      id = "g#{i}"
      {id, SurfaceSite.new!(id, rem(i * 37, 120) - 60, i * 36 - 165, altitude_km: i * 0.25)}
    end
  end

  defp stations(grid, tl) do
    epochs = for t <- grid, into: <<>>, do: <<t::signed-native-64, 0::signed-native-64>>
    times = for t <- grid, into: <<>>, do: <<t::float-native>>

    {:ok, rot} =
      FrameTransform.rotations({:tt, epochs}, Frame.itrf(), Frame.earth_inertial_j2000(), tl)

    for {id, site} <- sites(),
        into: %{},
        do: {id, C.station(Topocentric.prepare(site, CentralBody.earth()), times, rot)}
  end

  defp timeline(days) do
    {:ok, tl} = Timeline.prepare(:nominal, Epoch.new!(0, :tt), Epoch.new!(@day * days, :tt))
    tl
  end

  defp geometry, do: C.ground(:math.pi() / 18, maximum: 3500)

  def gateways(tracks, sky, k) do
    models =
      Map.new(sites(), fn {id, s} -> {id, {model(:downlink, 1000 * s.altitude_km), nil}} end)

    schedules =
      Map.new(sites(), fn {id, s} ->
        {id, [{0, 43200, 0.3 + s.altitude_km / 5}, {43200, @day, 0.8}]}
      end)

    stations = stations(0..@day//10, timeline(1))

    C.gateways(geometry(), tracks, stations, sky,
      columns: N.columns(models["g0"]),
      concurrency: k,
      defer: true
    )
    |> N.gateways(fn {_, g} -> models[g] end, schedules)
    |> Enum.to_list()
  end

  defp orbit(t) do
    n = :math.sqrt(398_600.4418 / :math.pow(6928, 3))
    u = n * t
    x = 6928 * :math.cos(u)
    y = 6928 * :math.sin(u)
    c = :math.cos(1.704)
    s = :math.sin(1.704)
    {t, x, y * c, y * s, -n * y, n * x * c, n * x * s}
  end

  def year(k, days, step) do
    tl = timeline(days)
    sky = CrosslinkExample.sky(days)
    vacuum = model(nil, 0)

    cases = [
      tracked: [:downlink, {:precompensated, :adaptive}],
      uplink: [{:precompensated, :adaptive}],
      tilt: [{:precompensated, :tilt}],
      wander: [:untracked],
      downlink: [:downlink],
      jitter: [:downlink],
      lognormal: [:downlink],
      lognormal_jitter: [:downlink],
      gamma_gamma: [:downlink],
      gamma_gamma_jitter: [:downlink]
    ]

    models =
      for {name, dirs} <- cases, into: %{} do
        sigma = if name in [:jitter, :lognormal_jitter, :gamma_gamma_jitter], do: 2.0e-6, else: 0

        law =
          case name do
            n when n in [:lognormal, :lognormal_jitter] -> {:extended_rytov, :lognormal}
            n when n in [:gamma_gamma, :gamma_gamma_jitter] -> {:extended_rytov, :gamma_gamma}
            _ -> :weak
          end

        {us, models} =
          :timer.tc(fn ->
            Map.new(sites(), fn {id, s} ->
              {id,
               for(
                 dir <- dirs,
                 do: model(dir, 1000 * s.altitude_km, sigma, law)
               )}
            end)
          end)

        IO.inspect({name, us / 10 / length(dirs)}, label: "prepare us/model")
        {name, models}
      end

    models = Map.put(models, :vacuum, Map.new(sites(), fn {id, _} -> {id, [vacuum, vacuum]} end))

    result =
      for day <- 0..(days - 1)//5, reduce: %{} do
        totals ->
          start = day * @day
          stop = min(day + 5, days) * @day
          # Pad chunks so acquisition is charged only once on straddling passes.
          grid = max(0, start - 1200)..min(days * @day, stop + 1200)//step

          {prep, {sat, stations}} =
            :timer.tc(fn -> {C.track(C.pack(Enum.map(grid, &orbit/1))), stations(grid, tl)} end)

          {geo, scans} =
            :timer.tc(fn ->
              C.gateways(geometry(), %{"sat" => sat}, stations, sky,
                columns: N.columns(models.tracked["g0"] |> List.to_tuple()),
                concurrency: k
              )
              |> Enum.map(fn {{_, g}, scan} ->
                windows =
                  for w <- scan.windows,
                      w.start_s >= start and w.start_s < stop,
                      w.end_s > w.start_s + 5,
                      do: %{w | usable_start_s: w.start_s + 5}

                {g, %{scan | windows: windows}}
              end)
            end)

          times =
            for {name, ms} <- models,
                reduce: %{
                  inputs: prep,
                  geometry: geo,
                  rows: Enum.sum_by(scans, fn {_, s} -> s.count end),
                  passes: Enum.sum_by(scans, fn {_, s} -> length(s.windows) end)
                } do
              acc ->
                {us, bits} =
                  :timer.tc(fn ->
                    OpticalBench.run(scans, k, fn {g, scan} ->
                      for {m, d} <-
                            Enum.zip(
                              ms[g],
                              if(name in [:uplink, :tilt], do: [:ba], else: [:ab, :ba])
                            ),
                          w <- O.evaluate(m, scan, direction: d).windows,
                          reduce: 0.0 do
                        sum -> sum + w.expected_bits
                      end
                    end)
                  end)

                acc |> Map.put(name, us) |> Map.put({name, :bits}, Enum.sum(bits))
            end

          Map.merge(totals, times, fn _, a, b -> a + b end)
      end

    IO.inspect(result, label: "wall us, gathered rows and expected bits")
  end
end
