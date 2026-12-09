defmodule Orbital.Astro.Environment.GeometryValidationRecords do
  @moduledoc "Bounded validation claims for Earth frames, station geometry and time scales."
  @behaviour Orbital.Assurance.ModelValidation.Provider
  @impl true
  def records do
    [
      %{
        "id" => "environment.earth_rotation.cio",
        "model" => "iau_2006_2000a_cio",
        "implementation" => "earth_orientation",
        "validation_level" => "validated",
        "covered_regime" =>
          "CIO rotation at the ERFA routine epochs, one PyERFA GCRF state with nonzero EOP, and EME2000 to ITRF over the two-hour observed Bulletin B baseline",
        "tolerances" => %{"position_m" => 0.002, "velocity_m_s" => 0.0001},
        "evidence" => [
          "Isolated ERFA CIO routines, a PyERFA transformed state and the Orekit frame-only comparison with the same inertial states"
        ],
        "known_limits" => [
          "ERFA routine checks cover fixed epochs. The Orekit comparison covers one EOP interval; the velocity transform omits polar-motion and precession-nutation matrix rates."
        ]
      },
      %{
        "id" => "environment.earth_rotation.teme",
        "model" => "vallado_gmst82_teme_of_date",
        "implementation" => "frame_transform",
        "validation_level" => "validated",
        "covered_regime" =>
          "GMST82 at MJD 53736 and one TEME/ITRF position, velocity and rotation with nonzero polar motion and LOD",
        "tolerances" => %{
          "position_km" => 2.0e-8,
          "velocity_km_s" => 2.0e-11,
          "matrix_row_norm" => 8.0e-14
        },
        "evidence" => [
          "Isolated ERFA GMST82 and PyERFA terrestrial-to-TEME state and matrix",
          "Composite PyERFA reductions of published SGP4 states"
        ],
        "known_limits" => ["TEME of date, Vallado GMST82 convention with zero TIO locator."]
      },
      %{
        "id" => "environment.frames.equinox",
        "model" => "iau_2006_2000a_equinox",
        "implementation" => "earth_orientation",
        "validation_level" => "validated",
        "covered_regime" =>
          "ERFA precession, nutation, bias and sidereal-time routine epochs and one PyERFA GCRF state transformed to MOD, TOD and EME2000",
        "tolerances" => %{"position_km" => 2.0e-8, "velocity_km_s" => 2.0e-11},
        "evidence" => ["Isolated ERFA routine checks and PyERFA state comparisons"],
        "known_limits" => ["Nominal of-date frame orientations at sampled instants."]
      },
      %{
        "id" => "time.scales",
        "model" => "epoch_scale_conversions",
        "implementation" => "time_scale",
        "validation_level" => "validated",
        "covered_regime" =>
          "Twelve directed scale conversions at JD 2453750.5 plus a fractional day, three UTC leap offsets (2003–2017), five geocentric TT/TDB samples from the 1972–2100 grid",
        "tolerances" => %{"scale_edge_s" => 1.0e-7, "tt_tdb_s" => 9.4e-6},
        "evidence" => ["ERFA split-date conversions and PyERFA geocentric dtdb samples"],
        "known_limits" => ["Geocentric TT/TDB approximation; UT1 requires a supplied DUT1."]
      },
      %{
        "id" => "geometry.wgs84_station",
        "model" => "ellipsoidal_topocentric_station",
        "implementation" => "topocentric",
        "validation_level" => "analysis",
        "covered_regime" =>
          "WGS-84 range and elevation at one station over the two-hour mission baseline; geometric azimuth and elevation for one supplied site normal",
        "tolerances" => %{"range_m" => 0.052, "elevation_deg" => 0.00001},
        "evidence" => [
          "Orekit station comparison including J2 propagation and the terrestrial transform",
          "ERFA hd2ae azimuth and elevation for a supplied site normal"
        ],
        "known_limits" => ["Composite comparison at one station; no refraction or terrain mask."]
      }
    ]
  end
end
