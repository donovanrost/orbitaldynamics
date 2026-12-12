# From orbital_studies, pass a DE440s kernel covering J2000 via DE440_KERNEL.
alias Orbital.Astro.Environment.{AnalyticSun, Ephemeris, EphemerisProvider}
alias Orbital.Astro.Propagators.{J2, J2Drag}
alias Orbital.Astro.Scenario
alias Orbital.Events.Events.Products
alias Orbital.Foundation.{Epoch, Frame, Spacecraft, StateVector}
alias Orbital.Studies.Manifest

defmodule SolarTiming do
  def us(f, n) do
    f.()

    times =
      for _ <- 1..7 do
        :erlang.garbage_collect()
        {us, _} = :timer.tc(fn -> Enum.each(1..n, fn _ -> f.() end) end)
        us / n
      end

    Enum.at(Enum.sort(times), 3)
  end
end

{:ok, m} = Manifest.from_file("../orbital_fixtures/studies/leo_access_demo.json")
study = for s <- m.study.scenarios, do: J2.propagate!(s, m.study.propagator_opts)

source =
  JSON.decode!(File.read!("../orbital_fixtures/studies/candidate_refresh_v1.json"))[
    "candidate_refresh"
  ]

initial = hd(source["accepted_planning_state"]["spacecraft_states"])

state =
  StateVector.new!(
    List.to_tuple(initial["state_vector"]["position_km"]),
    List.to_tuple(initial["state_vector"]["velocity_km_s"]),
    Epoch.new!(initial["epoch"]["seconds_since_j2000"]),
    Frame.earth_inertial_j2000()
  )

craft = Spacecraft.new!(:sat, initial["dry_mass_kg"], area_m2: 1.0, drag_coefficient: 2.2)

scenario =
  Scenario.new!(:refresh, craft, state,
    duration_s: source["remaining_horizon"]["ends_at_s"],
    output_step_s: 10.0
  )

{:ok, refresh} = J2Drag.propagate(scenario, max_step_s: 10.0)
{:ok, k} = Ephemeris.load(System.fetch_env!("DE440_KERNEL"))

{:ok, pos} =
  Ephemeris.prepare(k, :sun, :earth, {Epoch.new!(-1), Epoch.new!(3601)},
    axes: :eci_j2000,
    outputs: :position
  )

IO.inspect(
  {:position_us,
   SolarTiming.us(fn -> AnalyticSun.position(%AnalyticSun{}, 820_497_600.0) end, 50000)}
)

for {name, trajectories} <- [{:study, study}, {:refresh, [refresh]}],
    {label, opts} <- [
      {:explicit, [sun_direction: {1, 0, 0}]},
      {:analytic, []},
      {:spk, [sun_direction_provider: {EphemerisProvider, [prepared: pos]}]}
    ] do
  run = fn ->
    Enum.map(trajectories, fn tr ->
      {:ok, events} = Products.eclipse(tr, opts)
      length(events)
    end)
  end

  IO.inspect({name, label, run.(), SolarTiming.us(run, 15)}, charlists: :as_lists)
end
