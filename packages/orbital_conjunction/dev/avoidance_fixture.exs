defmodule AvoidanceFixture do
  alias Orbital.Foundation.{CentralBody, Spacecraft, StateVector, Frame, Epoch, Matrix}
  alias Orbital.Astro.{Scenario, Propagators.Numerical, ForceModels.AtmosphericDrag}
  alias Numerical.{Gravity, DOP853}

  def input(revs \\ 1) do
    r = 6878.1363
    mu = CentralBody.earth().mu_km3_s2
    v = :math.sqrt(mu / r * (1 + 1.5 * CentralBody.earth().j2 * (6378.1363 / r) ** 2))
    period = 2 * :math.pi() * r / v
    t = revs * period + 100
    initial = StateVector.new!({r, 0, 0}, {0, v, 0}, Epoch.new!(0), Frame.earth_inertial_j2000())
    sc = Spacecraft.new!(:chief, 90, propellant_mass_kg: 10, area_m2: 1, drag_coefficient: 2.2)
    scenario = Scenario.new!(:example, sc, initial, duration_s: t + 600)
    integrator = {DOP853, [max_step_s: 120, rel: 1.0e-12, retain_steps: 8192]}
    forces = [{Gravity, [degree: 2]}, {AtmosphericDrag, []}]
    {:ok, arc} = Numerical.propagate_at(scenario, forces, integrator, [t])
    [p] = arc.states
    {x, y, _} = p.position_km
    secondary = %{p | position_km: {x * 1.000001, y * 1.000001, 0}, velocity_km_s: {0, 0, v}}

    %{
      scenario: scenario,
      forces: forces,
      integrator: integrator,
      secondary: secondary,
      reference_s: t,
      window_s: {t - 20, t + 20},
      primary_covariance:
        {:inertial, Matrix.diagonal([1.0e-9, 1.0e-9, 1.0e-9, 1.0e-15, 1.0e-15, 1.0e-15])},
      secondary_covariance:
        {:inertial, Matrix.diagonal([0.001, 0.001, 0.001, 1.0e-10, 1.0e-10, 1.0e-10])},
      burns_s: for(i <- revs..1//-1, do: t - i * period),
      grid_m_s: [0.0001, 0.001, 0.01, 0.1, 0.5],
      directions: [{0, 1, 0}],
      threshold: {:pc, 1.0e-5},
      isp_s: 300,
      radius_km: 0.01,
      impact_s: [t + 500],
      gates: {0.00001, 0.02, 0.00001, 0.01}
    }
  end
end
