alias Orbital.Lifetime
alias Orbital.Lifetime.{Decay, Orbit, Reentry.Flight, Reentry.Footprint}

alias Orbital.Astro.{
  Environment.NRLMSISE00.Native,
  EarthOrientation.Timeline,
  ReferenceData.MsisWeather
}

:ok = Native.load("../orbital_astro/native/msis/target/release/liborbital_msis")
t = 852_033_600

input = fn p, n ->
  %{
    "epoch_s" => t,
    "orbit" => %{
      "perigee_km" => p,
      "apogee_km" => p,
      "inclination_deg" => 51.6,
      "raan_deg" => 23,
      "argument_of_perigee_deg" => 40,
      "mean_argument_of_latitude_deg" => 40
    },
    "area_m2" => 1,
    "mass_kg" => 100,
    "drag_coefficient" => 2.2,
    "cases" => %{"nominal" => "moderate"},
    "uncertainty" => %{"samples" => n, "drag_log_sigma" => 0.1}
  }
end

median = fn f ->
  f.()
  Enum.sort_by(for(_ <- 1..3, do: :timer.tc(f)), &elem(&1, 0)) |> Enum.at(1)
end

for p <- [195, 315], {n, workers} <- [{50, 1}, {50, 4}, {200, 4}, {800, 4}] do
  a = input.(p, n)
  {us, r} = median.(fn -> Lifetime.reentry!(a, max_concurrency: workers) end)
  row = r["nominal"]

  IO.inspect(
    {p, n, workers, us / 1.0e6, row["remaining_s"] / 86400, row["numerical_steps"],
     row["numerical_density_evaluations"]}
  )
end

w = MsisWeather.band!("moderate")

c =
  Decay.prepare(
    %{
      epoch: t,
      limit: 86400 * 100,
      floor: 120,
      backend: :native,
      weather: w,
      eop: Timeline.nominal(),
      interface: 80,
      handoff: 1.0,
      resolution: 1,
      step: 1
    },
    w
  )

a = {_, state, _} = Flight.initial(input.(195, 50)["orbit"], t)
{us, _} = median.(fn -> Orbit.mean(state, true) end)
IO.inspect({:mean_us, us})
{us, {row, last}} = median.(fn -> Flight.run(c, a, 0.022) end)
IO.inspect({:terminal_ms_day, us / 1000 * 86400 / row["remaining_s"]})
r = Lifetime.reentry!(input.(195, 50))
{us, _} = median.(fn -> Footprint.build(last, r["heuristic"], r["sampled"], c.eop) end)
IO.inspect({:track_us, us, length(r["footprint"]["track"])})
{us, _} = median.(fn -> JSON.encode!(r) end)
IO.inspect({:encode_us, us})

for {p, q} <- [{500, 500}, {250, 1723}] do
  args = input.(p, 50) |> put_in(["orbit", "apogee_km"], q)
  {s, _, _} = Flight.initial(args["orbit"], t)

  for phase <- [false, true] do
    mean = if phase, do: s, else: Map.delete(s, :u)
    {us, res} = median.(fn -> Decay.run(%{c | limit: 25 * Decay.year()}, mean, 0.0022, false) end)
    IO.inspect({:averaged_ms_year, p, phase, us / 1000 * Decay.year() / res.t})
  end
end

# Nearest sampled reference location, great-circle distance, including tails.
unit = fn p -> Orbital.Foundation.Ellipsoid.normal(p["latitude_deg"], p["longitude_deg"]) end
short = Lifetime.reentry!(input.(170, 200))
track = Enum.map(short["footprint"]["track"], unit)

distances =
  for draw <- short["sampled"]["draws"] do
    u = unit.(draw["point"])
    nearest = Enum.max_by(track, &Orbital.Foundation.Vector3.dot(u, &1))
    6371 * :math.acos(min(1.0, Orbital.Foundation.Vector3.dot(u, nearest)))
  end

sorted = Enum.sort(distances)
IO.inspect({:nearest_km, Enum.at(sorted, 99), Enum.at(sorted, 189), List.last(sorted)})
