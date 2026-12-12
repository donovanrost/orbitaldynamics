defmodule Orbital.Events.DenseBoundaryTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{Scenario, Propagators.Numerical}
  alias Numerical.{DOP853, Gravity}

  alias Orbital.Events.EventDetectors.{
    Eclipses,
    AccessWindows,
    TargetVisibility,
    GroundTrackCrossings
  }

  alias Orbital.Foundation.{CentralBody, Epoch, Frame, Spacecraft, StateVector, SurfaceSite}

  test "each sampled detector evaluates trial states on the retained ephemeris" do
    state =
      StateVector.new!(
        {7000, 0, 0},
        {0, 4.7, 5.9},
        Epoch.new!(0.0, :tdb),
        Frame.earth_inertial_j2000()
      )

    scenario =
      Scenario.new!(:dense_boundaries, Spacecraft.new!(:sat, 120, propellant_mass_kg: 5), state,
        central_body: CentralBody.earth(),
        maneuvers: [
          Orbital.Foundation.Maneuver.FiniteBurn.new!(
            :trim,
            Epoch.new!(600, :tdb),
            1800,
            1.0,
            300,
            {1, 0, 0},
            :vnc
          )
        ],
        duration_s: 21600,
        output_step_s: 60
      )

    {:ok, tr} =
      Numerical.propagate(scenario, [{Gravity, [degree: 2]}], {DOP853, [retain_steps: 2000]})

    site = SurfaceSite.new!(:site, 0, -60, minimum_elevation_deg: 5)
    # Sample velocities affect Hermite interiors but never the retained polynomials.
    modified = %{tr | states: Enum.map(tr.states, &%{&1 | velocity_km_s: {0, 0, 0}})}

    for {module, opts} <- [
          {Eclipses, []},
          {AccessWindows, [ground_station: site, earth_orientation: :synthetic]},
          {TargetVisibility, [target: site, earth_orientation: :synthetic]},
          {GroundTrackCrossings, [crossing: :latitude, latitude_deg: 20]}
        ] do
      assert {:ok, [_ | _] = events} = module.detect(tr, opts)
      assert Enum.all?(events, &(&1.metadata.interpolation == :dop853_dense_output))
      assert {:ok, ^events} = module.detect(modified, opts)
    end
  end
end
