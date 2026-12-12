defmodule Orbital.ManeuverDesign.Cases do
  @moduledoc false
  alias Orbital.Astro.Scenario
  alias Orbital.Astro.Propagators.Numerical.{Gravity, DOP853}
  alias Orbital.Foundation.{CentralBody, Frame, Epoch, StateVector, Spacecraft}
  alias Orbital.ManeuverDesign.Problem

  def base(opts \\ []) do
    body = CentralBody.earth()
    r = Keyword.get(opts, :radius, 6778.1363)
    v = :math.sqrt(body.mu_km3_s2 / r)
    i = Keyword.get(opts, :inclination, 0.45)

    s =
      StateVector.new!(
        {r, 0, 0},
        {0, v * :math.cos(i), v * :math.sin(i)},
        Epoch.new!(0.0),
        Frame.earth_inertial_j2000()
      )

    sc =
      Spacecraft.new!(:sat, 50.0, propellant_mass_kg: 50.0, area_m2: 4.0, drag_coefficient: 2.2)

    scenario =
      Scenario.new!(:targeting, sc, s,
        duration_s: 25000.0,
        output_step_s: 100.0,
        central_body: body
      )

    %Problem{
      scenario: scenario,
      mu: body.mu_km3_s2,
      controls: [],
      goals: [],
      forces: Keyword.get(opts, :forces, [{Gravity, []}]),
      integrator:
        {DOP853,
         [rel: 1.0e-13, abs_position_km: 1.0e-11, abs_velocity_km_s: 1.0e-14, max_step_s: 60]}
    }
  end
end
