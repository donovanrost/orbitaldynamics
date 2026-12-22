# Export the actual ten-second state anchors independently of access detection.
alias Orbital.Astro.{Scenario, Propagators.J2Drag}
alias Orbital.Foundation.{CentralBody, Epoch, Frame, Spacecraft, StateVector}

spacecraft =
  Spacecraft.new!("sat_a", 100.0, propellant_mass_kg: 5.0, area_m2: 2.0, drag_coefficient: 2.2)

cases =
  for t <- [0.0, (61330 - 51544) * 86400.0], velocity <- [{0.0, 7.5, 0.0}, {0.0, 4.5, 6.0}] do
    initial =
      StateVector.new!({7000.0, 0.0, 0.0}, velocity, Epoch.new!(t), Frame.earth_inertial_j2000())

    scenario =
      Scenario.new!("scenario_a", spacecraft, initial,
        duration_s: 1800.0,
        output_step_s: 10.0,
        central_body: CentralBody.earth()
      )

    {:ok, trajectory} = J2Drag.propagate(scenario, max_step_s: 10.0)

    %{
      epoch: t,
      velocity: Tuple.to_list(velocity),
      states:
        Enum.map(trajectory.states, fn s ->
          Tuple.to_list(s.position_km) ++ Tuple.to_list(s.velocity_km_s)
        end)
    }
  end

File.write!(hd(System.argv()), JSON.encode!(cases))
