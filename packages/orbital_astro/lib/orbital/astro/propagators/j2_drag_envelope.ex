defmodule Orbital.Astro.Propagators.J2DragEnvelope do
  @moduledoc "Exact configurations compared against independent fixed-step Orekit integrations."
  alias Orbital.Foundation.Epoch

  @limits %{"position_component_m" => 0.01, "velocity_component_m_s" => 1.0e-5}
  @path %{
    "epoch_s" => 0,
    "epoch_scale" => "tdb",
    "frame" => "eci_j2000",
    "backend" => "scalar_elixir",
    "numerical_method" => "rk4_fixed_step",
    "atmosphere_provider_id" => "environment.provider.atmosphere.exponential_reference",
    "atmosphere_source_revision" => "exponential-reference.v1",
    "earth_rotation_provider_id" => "environment.provider.earth_rotation.constant_rate",
    "earth_rotation_source_revision" => "constant-earth-rotation.v1"
  }

  # Independent declaration of the sample matrix. Report generation checks it
  # against the trajectories actually evaluated from the pinned generator input.
  @samples [
    {"combined_low_250km_i28_5deg_1h_step5s",
     [5429.451399971074, 3341.0366293517154, 1814.0348806073055],
     [-4.44799687971329, 5.582595961411001, 3.031102296026622], 3600.0, 150.0, 5.0, 0.00108262668,
     2.0e-11, 50.0, 100.0, 8.0, 2.4},
    {"combined_equatorial_300km_3h_step10s", [-3339.068149999999, 5783.435685735018, 0.0],
     [-6.690704975185055, -3.862880318491458, 0.0], 10800.0, 450.0, 10.0, 0.00108262668, 1.0e-11,
     55.0, 150.0, 6.0, 2.3},
    {"combined_nominal_400km_i51_6deg_6h_step10s", [6778.1363, 0.0, 0.0],
     [0.0, 4.763308134550261, 6.009799179514738], 21600.0, 900.0, 10.0, 0.00108262668, 3.89e-12,
     60.0, 120.0, 4.0, 2.2},
    {"combined_eccentric_300x800km_i63_4deg_12h_step15s", [6678.1363, 0.0, 0.0],
     [0.0, 3.521140028253597, 7.031554155526923], 43200.0, 1800.0, 15.0, 0.00108262668, 5.0e-12,
     60.0, 250.0, 5.0, 2.3},
    {"combined_mid_650km_i75deg_18h_step20s",
     [-6086.544577059571, -909.5077630081819, -3394.3291814248487],
     [3.765466641449639, -1.688012515995382, -6.299748473506938], 64800.0, 2700.0, 20.0,
     0.00108262668, 2.0e-12, 65.0, 350.0, 2.0, 2.1},
    {"combined_high_800km_i98deg_24h_step30s",
     [3589.068150000001, 865.1623990642809, -6155.9503392472725],
     [6.453475554182092, -0.518547262540266, 3.689655491504226], 86400.0, 3600.0, 30.0,
     0.00108262668, 1.0e-12, 70.0, 500.0, 1.0, 2.0},
    {"j2_only_zero_density_500km_i45deg_6h_step10s",
     [-3439.0681500000032, -4211.98107907866, -4211.981079078659],
     [6.592712402544846, -2.691463567858844, -2.691463567858844], 21600.0, 900.0, 10.0,
     0.00108262668, 0.0, 60.0, 200.0, 5.0, 2.2},
    {"drag_only_zero_j2_300km_polar_6h_step10s", [1728.428860230481, 0.0, 6450.584323648522],
     [-7.462511726989285, 0.0, 1.999573990754562], 21600.0, 900.0, 10.0, 0.0, 1.0e-11, 50.0,
     100.0, 8.0, 2.4}
  ]
  @regions (for {id, r, v, duration, output, step, j2, rho, h, mass, area, cd} <- @samples do
              parameters =
                Map.merge(@path, %{
                  "initial_position_km" => r,
                  "initial_velocity_km_s" => v,
                  "duration_s" => duration,
                  "output_step_s" => output,
                  "integrator_step_s" => step,
                  "mu_km3_s2" => 398_600.4418,
                  "equatorial_radius_km" => 6378.1363,
                  "j2" => j2,
                  "earth_rotation_rate_rad_s" => 7.292115e-5,
                  "atmosphere_reference_altitude_km" => 400.0,
                  "atmosphere_reference_density_kg_m3" => rho,
                  "atmosphere_scale_height_km" => h,
                  "spacecraft_mass_kg" => mass,
                  "spacecraft_drag_area_m2" => area,
                  "spacecraft_drag_coefficient" => cd
                })

              %{
                "id" => id,
                "parameters" => parameters,
                "tolerances" => @limits,
                "evidence" => [%{"source" => "orekit.j2_drag_envelope", "case" => id}]
              }
            end)

  def record do
    %{
      "id" => "propagator.j2_drag.orekit_envelope",
      "refines" => "propagator.j2_drag",
      "input_roles" => ~w(space_weather leap_seconds),
      "model" => "fixed_step_earth_j2_with_co_rotating_reference_atmosphere_drag",
      "implementation" => "j2_drag",
      "validation_level" => "validated",
      "datasets" => [
        %{
          "ref" =>
            "truth.orekit.j2_drag_envelope@sha256:533f3179aef9e45363e587dc6a7ce6b550aa96aa0abb424ff691eea549e10f34",
          "version" => "1"
        }
      ],
      "scope" => %{"regions" => @regions},
      "covered_regime" =>
        "200 Cartesian states on eight exact Earth EME2000/TDB grids from J2000. Six combined J2 and co-rotating exponential drag arcs, one zero-density arc and one zero-J2 arc.",
      "tolerances" => @limits,
      "evidence" => [
        "Independent Orekit 13.1.7 and scalar implementations of the same fixed-step RK4 discretisation and force settings. Peak component errors per arc span 0.13–3.1 µm and 0.12–3.1 nm/s."
      ],
      "known_limits" => [
        "No physical drag or continuous-dynamics accuracy claim. Excludes prefixes, unsampled combinations, durations beyond 24 hours, other backends or providers, EOP, radiation pressure, third bodies, tides, maneuvers and certification."
      ]
    }
  end

  @doc "Add the common fixed-step reference path to the per-case generator inputs."
  def sample_parameters(inputs), do: Map.merge(@path, inputs)

  def parameters(%{states: [first, second | _] = states, assumptions: a}) do
    with %{
           epoch: %Epoch{scale: :tdb, seconds: 0, femtoseconds: 0},
           frame: %{name: :eci_j2000},
           position_km: {_, _, _} = r,
           velocity_km_s: {_, _, _} = v
         } <- first,
         %{epoch: %Epoch{seconds: cadence, femtoseconds: 0}} when cadence > 0 <- second,
         %{
           builtin_exponential_atmosphere: true,
           backend: :scalar_elixir,
           numerical_method: :rk4_fixed_step,
           frame: :eci_j2000,
           epoch_scale: :tdb,
           force_models: [:point_mass_two_body, :j2, :atmospheric_drag],
           force_composition: :single_acceleration_sum_per_rk4_stage,
           atmosphere_provider: %{parameters: p}
         }
         when is_map(p) <- a,
         true <- grid?(states, 0, cadence) do
      {:ok,
       Map.merge(@path, %{
         "initial_position_km" => Tuple.to_list(r),
         "initial_velocity_km_s" => Tuple.to_list(v),
         "duration_s" => a[:duration_s],
         "output_step_s" => cadence,
         "integrator_step_s" => a[:max_step_s],
         "mu_km3_s2" => a[:mu_km3_s2],
         "equatorial_radius_km" => a[:equatorial_radius_km],
         "j2" => a[:j2],
         "earth_rotation_rate_rad_s" => a[:earth_rotation_rate_rad_s],
         "atmosphere_reference_altitude_km" => p["reference_altitude_km"],
         "atmosphere_reference_density_kg_m3" => p["reference_density_kg_m3"],
         "atmosphere_scale_height_km" => p["scale_height_km"],
         "spacecraft_mass_kg" => a[:spacecraft_mass_kg],
         "spacecraft_drag_area_m2" => a[:drag_area_m2],
         "spacecraft_drag_coefficient" => a[:drag_coefficient],
         "atmosphere_provider_id" => a[:atmosphere_provider_id],
         "atmosphere_source_revision" => a[:atmosphere_provider_source_revision],
         "earth_rotation_provider_id" => a[:earth_rotation_provider_id],
         "earth_rotation_source_revision" => a[:earth_rotation_source_revision]
       })}
    else
      _ -> {:error, :unsupported_path_or_grid}
    end
  end

  def parameters(_), do: {:error, :missing_states}

  defp grid?([], 25, _), do: true

  defp grid?(
         [
           %{epoch: %Epoch{scale: :tdb, seconds: t, femtoseconds: 0}, frame: %{name: :eci_j2000}}
           | rest
         ],
         i,
         step
       )
       when i < 25 and t == i * step, do: grid?(rest, i + 1, step)

  defp grid?(_, _, _), do: false
end
