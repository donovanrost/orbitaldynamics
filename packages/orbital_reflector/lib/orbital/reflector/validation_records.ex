defmodule Orbital.Reflector.ValidationRecords do
  @moduledoc "Analytical checks for the planning model's ideal flat mirror."
  @behaviour Orbital.Assurance.ModelValidation.Provider

  alias Orbital.Reflector.Models.Illumination

  @impl true
  def records do
    [
      %{
        "id" => Illumination.id() <> ".flat_mirror_illumination.v1",
        "model" => "flat_mirror_illumination.v1",
        "implementation" => Illumination.id(),
        "validation_level" => "analysis",
        "covered_regime" =>
          "Ideal 400 m² mirror overhead at 600 and 1200 km, Sun 10 degrees below the site horizon. Specular direction, absolute irradiance at 600 km, transmitted power, inverse-square irradiance and linear footprint scaling.",
        "datasets" => [],
        "evidence" => [
          "orbital_mission_reference/test/orbital/mission_reference/physics_test.exs — ideal mirror normal, overhead nominal irradiance and nominal footprint conservation and scaling"
        ],
        "known_limits" => Illumination.validation_limits(),
        "tolerances" => %{
          "direction_norm" => 1.0e-12,
          "irradiance_w_m2" => 1.0e-12,
          "power_w" => 1.0e-7,
          "scaling_ratio" => 1.0e-10
        }
      }
    ]
  end
end
