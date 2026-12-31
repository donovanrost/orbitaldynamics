defmodule Orbital.ManeuverDesign.Injection do
  @moduledoc false
  alias Orbital.Astro.Scenario
  alias Orbital.Astro.Propagators.Numerical.{DOP853, Gravity}

  alias Orbital.Foundation.{
    CentralBody,
    Epoch,
    Frame,
    Maneuver.ImpulsiveBurn,
    Spacecraft,
    StateVector
  }

  alias Orbital.ManeuverDesign.{Control, Problem}

  # Vallado Example 6-1, targeting the transfer energy after injection.
  @mu 398_600.4415
  @r 6378.1363 + 191.3411
  @a (@r + (6378.1363 + 35_781.34857)) / 2
  @speed :math.sqrt(@mu / @r)
  @injection :math.sqrt(@mu * (2 / @r - 1 / @a)) - @speed

  def cases, do: [:transfer, :dry, :bound, :rank, :stall, :limit, :converged, :active]

  def input(name) do
    epoch = Epoch.new!(0.0)
    estimate = StateVector.new!({@r, 0, 0}, {0, @speed, 0}, epoch, Frame.earth_inertial_j2000())
    fuel = if name == :dry, do: 1.0e-6, else: 70.0
    spacecraft = Spacecraft.new!(:vehicle, 30.0, propellant_mass_kg: fuel)

    transverse =
      case name do
        :converged -> @injection
        :dry -> 1.0e-8
        _ -> 1.0
      end

    normal = if name == :active, do: 0.1, else: 0.0
    burn = ImpulsiveBurn.new!("TOI", epoch, {0, transverse, normal}, :rtn, isp_s: 300)

    scenario =
      Scenario.new!(:recorded_estimate, spacecraft, estimate,
        central_body: CentralBody.new!(:earth, @mu),
        duration_s: 20_000,
        output_step_s: 60,
        maneuvers: [burn]
      )

    base =
      Problem.new(
        scenario,
        [{Gravity, []}],
        {DOP853,
         [rel: 1.0e-13, abs_position_km: 1.0e-11, abs_velocity_km_s: 1.0e-14, max_step_s: 30]}
      )

    t = %Control{
      burn_id: burn.id,
      parameter: :dv_2,
      lower: 0,
      upper: if(name == :bound, do: 2, else: 3.14159),
      scale: 1.0,
      max_step: 0.5
    }

    n = %{t | parameter: :dv_3, lower: -1, upper: 0.1}
    z = %{at: 60, quantity: :z, target: 1, tolerance: 0.5}
    energy = %{at: 60, quantity: :a, target: @a, tolerance: 1.0e-5}

    {controls, goals} =
      case name do
        :rank -> {[t], [z]}
        :stall -> {[n], [z, %{z | target: -1}]}
        :active -> {[t, n], [energy]}
        _ -> {[t], [energy]}
      end

    {%{base | controls: controls, goals: goals},
     [max_iterations: if(name in [:limit, :converged], do: 0, else: 16)]}
  end
end
