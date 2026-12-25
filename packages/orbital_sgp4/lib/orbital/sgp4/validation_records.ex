defmodule Orbital.Sgp4.ValidationRecords do
  @moduledoc "Implementation verification against the published Vallado TEME vectors."
  @behaviour Orbital.Assurance.ModelValidation.Provider
  @impl true
  def records do
    [
      %{
        "id" => "propagator.sgp4",
        "datasets" => [
          %{
            "ref" =>
              "standard_suite.vallado@sha256:4a7b5c0c1df3aca4c4383f8c46e8af0657ee60d8e7c0a2180451685635f5d056",
            "version" => "1"
          }
        ],
        "model" => "vallado_sgp4_sdp4",
        "implementation" => "sgp4",
        "validation_level" => "validated",
        "covered_regime" =>
          "Published WGS-72 improved-mode verification cases for near-Earth, deep-space and resonant GP elements.",
        "tolerances" => %{
          "position_component_km" => 1.0e-8,
          "extended_arc_position_component_km" => 2.0e-7,
          "velocity_component_km_s" => 1.0e-9
        },
        "evidence" => [
          "Vallado TEME verification output and first failing offsets",
          "PyERFA terrestrial and celestial frame comparisons"
        ],
        "known_limits" => [
          "Implementation fidelity only. Physical orbit prediction error depends on element age and quality.",
          "No maneuvers or SGP4-XP."
        ]
      }
    ]
  end
end
