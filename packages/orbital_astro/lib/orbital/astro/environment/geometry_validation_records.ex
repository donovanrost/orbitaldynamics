defmodule Orbital.Astro.Environment.GeometryValidationRecords do
  @moduledoc "Bounded model claims for the physical terrestrial-frame and station comparisons."
  @behaviour Orbital.Assurance.ModelValidation.Provider
  @impl true
  def records do
    [
      %{
        "id" => "environment.earth_rotation.cio",
        "model" => "iau_2006_2000a_cio",
        "implementation" => "earth_orientation",
        "validation_level" => "analysis",
        "covered_regime" =>
          "EME2000 to ITRF over the two-hour observed Bulletin B mission baseline",
        "tolerances" => %{"position_m" => 0.002, "velocity_m_s" => 0.0001},
        "evidence" => ["Orekit frame-only comparison with the same inertial states"],
        "known_limits" => [
          "One EOP interval; the velocity transform omits polar-motion and precession-nutation matrix rates."
        ]
      },
      %{
        "id" => "geometry.wgs84_station",
        "model" => "ellipsoidal_topocentric_station",
        "implementation" => "topocentric",
        "validation_level" => "analysis",
        "covered_regime" =>
          "WGS-84 range and elevation at one station over the two-hour mission baseline",
        "tolerances" => %{"range_m" => 0.052, "elevation_deg" => 0.00001},
        "evidence" => [
          "Orekit station comparison including J2 propagation and the terrestrial transform"
        ],
        "known_limits" => ["Composite comparison at one station; no refraction or terrain mask."]
      }
    ]
  end
end
