# Run from orbital_events with ERL_FLAGS="+S 1:1" mix run ../orbital_bench/dev/solar_pressure.exs
alias Orbital.Astro.{Environment.AnalyticSun, Environment.Ephemeris, Environment.Shadow, Scenario}
alias Orbital.Astro.ForceModels.{Force, SolarRadiationPressure, ThirdBody}
alias Orbital.Astro.Propagators.Numerical
alias Orbital.Events.EventDetectors.Eclipses
alias Orbital.Foundation.{Epoch, Frame, Spacecraft, StateVector, Vector3}

defmodule SolarPressureTiming do
  def us(label, n, fun) do
    fun.()

    times =
      for _ <- 1..7 do
        :erlang.garbage_collect()
        {time, _} = :timer.tc(fn -> Enum.each(1..n, fn _ -> fun.() end) end)
        time / n
      end

    IO.inspect({label, Enum.at(Enum.sort(times), 3)}, charlists: :as_lists)
  end

  def stats(tr),
    do:
      Map.take(tr.assumptions.controller.stats, [
        :accepted,
        :rejected,
        :stage_rhs,
        :initial_rhs,
        :dense_rhs
      ])

  def elapsed(tr), do: List.last(tr.states).epoch.seconds_since_j2000
  def difference(a, b), do: Vector3.norm(Vector3.subtract(a.position_km, b.position_km)) * 1000

  def split(s, forces, stops) do
    Enum.reduce(stops, {s.initial_state, %{}}, fn t, {state, stats} ->
      duration = t - state.epoch.seconds_since_j2000
      piece = %{s | initial_state: state, duration_s: duration, output_step_s: duration}
      {:ok, tr} = Numerical.propagate(piece, forces, {Numerical.DOP853, [locate_contacts: false]})
      {List.last(tr.states), Map.merge(stats, stats(tr), fn _, a, b -> a + b end)}
    end)
  end
end

epoch = Epoch.new!(827_280_000, :tai)

craft =
  Spacecraft.new!(:test, 100,
    solar_radiation_pressure_area_m2: 10,
    solar_radiation_pressure_coefficient: 1.3
  )

scenario = fn r, v, dt, step ->
  Scenario.new!(:benchmark, craft, StateVector.new!(r, v, epoch, Frame.earth_inertial_j2000()),
    duration_s: dt,
    output_step_s: step
  )
end

leo = scenario.({6778.137, 100, 51}, {-0.3, 7.6, 0.81}, 86400, 15)
geo = scenario.({42164, 0, 0}, {0, 3.074, 0.03}, 604_800, 120)
{:ok, k} = Ephemeris.load("../orbital_astro/test/fixtures/ephemeris/de440s-excerpt.bsp")

handles =
  for body <- [:sun, :moon] do
    {:ok, h} =
      Ephemeris.prepare(k, body, :earth, {epoch, Epoch.shift(epoch, 31 * 86400)},
        axes: :eci_j2000,
        outputs: :position
      )

    {body, h}
  end

srp = {SolarRadiationPressure, handles}

third =
  {ThirdBody,
   [
     {handles[:sun], 132_712_440_041.27942, "DE440"},
     {handles[:moon], 4902.8001184575496, "DE440"}
   ]}

j2 = {Numerical.Gravity, [degree: 2]}
t = epoch.seconds_since_j2000
sun = Ephemeris.position(handles[:sun], Orbital.Astro.Environment.EphemerisTime.tdb(t, :tai))
u = Vector3.scale(sun, 1 / Vector3.norm(sun))
cross = Vector3.cross(u, {0, 0, 1})
side = Vector3.scale(cross, 1 / Vector3.norm(cross))
dark = Vector3.scale(u, -7000)
pen = Vector3.add(dark, Vector3.scale(side, 6378.1363))
bodies = [{{0, 0, 0}, 6378.1363}]

for {key, r} <- [sunlit: Vector3.scale(u, 7000), penumbra: pen] do
  for grad <- [false, true],
      do:
        SolarPressureTiming.us({:shadow_us, key, grad}, 10000, fn ->
          Shadow.lighting(r, sun, bodies, grad)
        end)

  for {name, spec} <- [j2: [j2], third: [j2, third], shared: [j2, third, srp]] do
    {:ok, p} = Force.prepare_all(spec, leo)
    rhs = Force.compile(p)
    SolarPressureTiming.us({:rhs_us, key, name}, 10000, fn -> rhs.(t, r, {0, 0, 0}) end)

    if name == :shared do
      [g, tb, s] = Enum.map(p, &Force.compile([&1]))

      SolarPressureTiming.us({:rhs_us, key, :unshared}, 10000, fn ->
        Vector3.add(Vector3.add(g.(t, r, nil), tb.(t, r, nil)), s.(t, r, nil))
      end)
    end
  end
end

# Two offset foreground discs intersect the same part of the Sun.
overlap = [{{380_000, 1100, 100}, 1737.4}, {{420_000, 1200, -900}, 1737.4}]

for grad <- [false, true],
    do:
      SolarPressureTiming.us({:mutual_us, grad}, 1000, fn ->
        Shadow.lighting({0, 0, 0}, {149_597_870.7, 0, 0}, overlap, grad)
      end)

for {name, s} <- [leo: leo, geo: geo] do
  forces = [{Numerical.Gravity, []}, srp]
  {:ok, scan} = Numerical.propagate(s, forces, {Numerical.DOP853, [locate_contacts: false]})
  {:ok, events} = Eclipses.detect(scan, handles)

  contacts =
    events
    |> Enum.flat_map(& &1.metadata.contacts)
    |> Enum.flat_map(&[&1.starts_at_s, &1.ends_at_s])
    |> Enum.uniq()
    |> Enum.sort()

  stop = SolarPressureTiming.elapsed(scan)
  stops = Enum.filter(contacts, &(&1 > t and &1 < stop)) ++ [stop]

  {:ok, ref} =
    Numerical.propagate(
      %{s | output_step_s: s.duration_s},
      forces,
      {Numerical.DOP853,
       [
         locate_contacts: false,
         max_step_s: 2,
         abs_position_km: 1.0e-10,
         abs_velocity_km_s: 1.0e-13,
         rel: 1.0e-14
       ]}
    )

  truth = List.last(ref.states)
  {split, stats} = SolarPressureTiming.split(s, forces, stops)

  {:ok, direct} =
    Numerical.propagate(
      %{s | output_step_s: s.duration_s},
      forces,
      {Numerical.DOP853, [locate_contacts: false]}
    )

  run = fn opts ->
    {:ok, tr} =
      Numerical.propagate(%{s | output_step_s: s.duration_s}, forces, {Numerical.DOP853, opts})

    {SolarPressureTiming.difference(List.last(tr.states), truth), SolarPressureTiming.stats(tr)}
  end

  IO.inspect({:automatic_contacts, name, run.([])})
  IO.inspect({:integrator_contacts, name, run.(contact_epochs_s: stops, locate_contacts: false)})
  cap = if name == :leo, do: 85, else: 125
  IO.inspect({:comparison_cap, name, cap, run.(max_step_s: cap, locate_contacts: false)})

  IO.inspect(
    {:endpoint_m, name, :default, SolarPressureTiming.difference(List.last(direct.states), truth),
     SolarPressureTiming.stats(direct)}
  )

  IO.inspect(
    {:endpoint_m, name, :split, SolarPressureTiming.difference(split, truth), stats,
     :discovery_cost, SolarPressureTiming.stats(scan)}
  )
end

for {name, s} <- [
      leo: %{leo | duration_s: 21600, output_step_s: 10},
      geo: %{geo | duration_s: 30 * 86400, output_step_s: 300}
    ] do
  {:ok, tr} = Numerical.propagate(s, [{Numerical.Gravity, []}], {Numerical.DOP853, []})

  for {label, f} <- [
        cylinder: fn -> Eclipses.detect_cylindrical(tr, sun_direction_provider: AnalyticSun) end,
        earth: fn -> Eclipses.detect(tr, Keyword.take(handles, [:sun])) end,
        both: fn -> Eclipses.detect(tr, handles) end
      ] do
    {:ok, _} = f.()
    SolarPressureTiming.us({:search_us, name, label}, 3, f)
  end
end

{:ok, reference} =
  Numerical.propagate(
    %{leo | duration_s: 21600, output_step_s: 10},
    [{Numerical.Gravity, []}],
    {Numerical.DOP853, []}
  )

{:ok, cylinder} = Eclipses.detect_cylindrical(reference, sun_direction_provider: AnalyticSun)
{:ok, conical} = Eclipses.detect(reference, [])

complete = fn events ->
  Enum.find(
    events,
    &(&1.starts_at.seconds_since_j2000 > t and &1.ends_at.seconds_since_j2000 < t + 21600)
  )
end

old = complete.(cylinder)
new = complete.(conical)
ingress = new.starts_at.seconds_since_j2000 - old.starts_at.seconds_since_j2000
egress = new.ends_at.seconds_since_j2000 - old.ends_at.seconds_since_j2000
IO.inspect({:reference_shift_s, ingress, egress, egress - ingress})

observer = {0.0, 0.0, 0.0}
source = {149_597_870.7, 0.0, 0.0}
{_, gradient} = Shadow.lighting(observer, source, overlap, true)

coarse =
  for i <- 0..2 do
    {plus, _} = Shadow.lighting(put_elem(observer, i, 0.01), source, overlap)
    {minus, _} = Shadow.lighting(put_elem(observer, i, -0.01), source, overlap)
    (plus - minus) / 0.02
  end

IO.inspect(
  {:mutual_gradient_difference_per_km,
   Vector3.norm(Vector3.subtract(gradient, List.to_tuple(coarse)))}
)

for {name, lit} <- [
      geo: %{geo | duration_s: 1800, output_step_s: 1800},
      leo: %{leo | duration_s: 600, output_step_s: 600}
    ],
    auto <- [false, true] do
  run = fn ->
    Numerical.propagate(
      lit,
      [{Numerical.Gravity, []}, srp],
      {Numerical.DOP853, [locate_contacts: auto]}
    )
  end

  {:ok, tr} = run.()
  SolarPressureTiming.us({:sunlit_arc_us, name, auto, SolarPressureTiming.stats(tr)}, 50, run)
end
