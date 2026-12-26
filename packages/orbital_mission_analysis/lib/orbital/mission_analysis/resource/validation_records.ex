defmodule Orbital.MissionAnalysis.Resource.ValidationRecords do
  @moduledoc "Analytical checks for specific resource variants, independent of installed hardware."
  @behaviour Orbital.Assurance.ModelValidation.Provider

  alias Orbital.MissionAnalysis.Resource.{Battery, ReactionWheels}
  alias Orbital.MissionAnalysis.Resource.Generation.SolarArray

  @tests "orbital_mission_analysis/test/orbital/mission_analysis/resource/"
  @synthetic "Synthetic component data. No laboratory or measured curve comparison."
  @unconditioned "Array input clipping is outside this comparison."
  @wheel_data %{
    "ref" =>
      "truth.reaction_wheels@sha256:7db837020e8eb03a6037cb4ce08d5f3f7ea108281051c6f0992c22c693d5d1dc",
    "version" => "1"
  }

  @impl true
  def records do
    [
      claim(
        Battery.id(),
        "ideal_energy_balance_v1",
        "One 300 Wh pack with 0.8 charge and 0.9 discharge efficiency. One-hour 90 W discharge and 200 W charge, with separate full and empty boundary checks.",
        [
          @tests <>
            "battery_test.exs — watt-second conversion and distinct efficiencies, capacity curtailment and unmet demand"
        ],
        %{"energy_wh" => 1.0e-12},
        [@synthetic, "No terminal voltage or thermal response."]
      ),
      claim(
        Battery.id(),
        "rate_limited_energy_balance_v2",
        "One 300 Wh pack with 0.8/0.9 efficiencies. Piecewise generation at 60/45 W charge/discharge limits and 250 seeded 1–5 h steps at 70/55 W limits.",
        [
          @tests <>
            "battery_test.exs — piecewise sunlight and eclipse, seeded intervals balancing bus energy and storage across both clips"
        ],
        %{"energy_balance_wh" => 1.0e-10},
        [@synthetic, "Constant bus limits only."]
      ),
      claim(
        Battery.id(),
        "equivalent_circuit_v1",
        "Single RC branch with constant-current cutoff, exponential constant-voltage taper and capacitor energy balance. Power orbit compared with independent RK4 integration.",
        [
          @tests <>
            "circuit_test.exs — CC to cutoff, CC then exponential CV, polarization step and capacitor energy",
          @tests <>
            "electrical_test.exs — coupled terminal voltage, shunting, load shedding and polarization convergence against RK4",
          "orbital_bench/test/orbital/bench/plan_validation/circuit_test.exs — power orbit and RC charge taper converge against independent integration"
        ],
        %{
          "cutoff_v" => 1.0e-10,
          "soc_coarse" => 1.0e-4,
          "soc_fine" => 1.0e-5,
          "polarization_coarse_v" => 0.002,
          "polarization_fine_v" => 0.0002
        },
        [@synthetic, "Ageing and long-term degradation are outside the comparison."]
      ),
      claim(
        ReactionWheels.id(),
        "wheel_array_momentum.v2",
        "Three-wheel momentum and motor demand along eight prescribed attitude paths at 1 s and 0.25 s steps against an independent body-frame RK4 gyrostat.",
        [
          @tests <>
            "reaction_wheels_test.exs — constant disturbance, unloading, zero-torque conservation and gyroscopic coupling",
          "Orbital.MissionReference.ReactionWheelQualityCases — scalar peak and final momentum",
          "orbital_mission_reference/test/orbital/mission_reference/wheel_check_test.exs — both cadences (mix orbital.mission.verify_wheels)"
        ],
        %{"absolute_1s" => 1.0e-4, "absolute_0.25s" => 1.0e-5, "conservation_nms" => 1.0e-8},
        [
          @synthetic,
          "Prescribed paths and sampled capacity checks exclude generated attitudes and continuous feasibility."
        ],
        [@wheel_data]
      ),
      claim(
        SolarArray.id(),
        "body_fixed_solar_array_v1",
        "One-sided cosine projection, constant conversion, cylindrical shadow contacts and seeded ray-sphere intersections.",
        [
          @tests <>
            "solar_array_test.exs — panel projection, independent circular-orbit contact angles and separate forward ray-sphere calculation"
        ],
        %{"projection_w" => 1.0e-10},
        [@unconditioned, "No measured angular response."]
      ),
      claim(
        SolarArray.id(),
        "rated_cell_v2",
        "AM0 cell efficiency with packing, wiring, mismatch, temperature and life factors. One end-of-life power point at 1e15 electrons/cm² compared with tabulated voltage times current.",
        [
          @tests <>
            "solar_array_test.exs — rated conversion loss product and bare-cell end-of-life maximum power"
        ],
        %{"loss_product_w" => 1.0e-10, "end_of_life_w" => 0.003},
        [
          @unconditioned,
          "Beginning-of-life power sets the efficiency. One end-of-life point does not validate a degradation curve."
        ]
      ),
      claim(
        SolarArray.id(),
        "rated_assembly_v2",
        "AM0 assembly with wiring included in efficiency, separate mismatch and a 20 K temperature increase.",
        [
          @tests <>
            "solar_array_test.exs — assembly efficiency includes wiring and omits cell packing"
        ],
        %{"power_w" => 1.0e-10},
        [@synthetic, @unconditioned]
      ),
      claim(
        SolarArray.id(),
        "electrical_solar_array_v1",
        "Single-diode current and voltage against independent bisection at 190, 301 and 405 K and five fluxes spanning 0–1700 W/m². DET, bypass knees and masked single and parallel MPPT voltage sweeps.",
        [
          @tests <>
            "electrical_test.exs — implicit terminal equation, regulated and battery-bus DET and bypass knees, global tracking and parallel MPPT against independent sweeps",
          @tests <>
            "shadow_test.exs — structural transmission against independent rays, achieved-angle contacts and reserve reversals"
        ],
        %{
          "absolute_error" =>
            "1e-9 times max(1, absolute reference value) for current, voltage or peak power"
        },
        [@synthetic, "No independent fit of the diode parameters."]
      ),
      claim(
        "mission_analysis.solar_array_drive",
        "solar_array_drive_v1",
        "One and two joints under four attitude laws and two travel ranges. Independent incidence maximization, rates against extrapolated finite differences and achieved-angle power at hard stops.",
        [
          "orbital_attitude/test/articulation_test.exs — independent incidence search across laws and stops, analytic rates on free and constrained branches",
          @tests <>
            "solar_array_test.exs — offsets, hard stops, eclipse tracking and bus projection"
        ],
        %{"incidence_cosine" => 1.0e-10, "joint_rate_rad_s" => 1.0e-8, "power_w" => 1.0e-10},
        [@synthetic, "Actual actuator dynamics and tracking error are excluded."]
      )
    ]
  end

  defp claim(model, variant, regime, evidence, tolerances, limits, datasets \\ []) do
    %{
      "id" => model <> "." <> variant,
      "model" => variant,
      "implementation" => model,
      "validation_level" => "analysis",
      "covered_regime" => regime,
      "datasets" => datasets,
      "evidence" => evidence,
      "known_limits" => [
        "Internal analytical and numerical checks only. No external validation or flight-fidelity claim."
        | limits
      ],
      "tolerances" => tolerances
    }
  end
end
