defmodule Orbital.Astro.Environment.GeometryValidationRecords do
  @moduledoc "Bounded validation claims for Earth frames, station geometry and time scales."
  @behaviour Orbital.Assurance.ModelValidation.Provider
  @pyerfa "frames.environment.earth_rotation.cio"
  @frames %{
    "ref" =>
      "standard_suite.frames@sha256:1b2d914601ecbf0237a70937f0249147f57b70851876772b26c81d598f912b6b",
    "version" => "1"
  }
  @mission %{
    "ref" =>
      "truth.orekit.itrf_eop_mission_baseline@sha256:e25413b0e6e680328a40c8beb848f5dae8fb51e72d667ced49af627c7d7e78ec",
    "version" => "1"
  }
  @impl true
  def records do
    [
      Orbital.Astro.Environment.GeodeticSamples.record(),
      %{
        "id" => "environment.earth_rotation.cio",
        "input_roles" => ~w(earth_orientation leap_seconds),
        "datasets" => [
          %{
            "ref" =>
              "standard_suite.vallado@sha256:5abf813b5720482512dc91fbc675ddb780af3349a3232d7137644bf4fa687552",
            "version" => "1"
          },
          @mission
        ],
        "model" => "iau_2006_2000a_cio",
        "implementation" => "earth_orientation",
        "validation_level" => "analysis",
        "covered_regime" => "Earth orientation for analysis with caller-supplied EOP.",
        "tolerances" => %{},
        "evidence" => [
          "Composite Orekit mission and Vallado state comparisons. Isolated sample limits belong to the reference-sample record."
        ],
        "known_limits" => [
          "No numeric tolerance is claimed outside the reference samples.",
          "EOP quality and interpolation depend on the source. One-sided derivatives can change at interpolation nodes."
        ]
      },
      %{
        "id" => "environment.earth_rotation.cio.reference_samples",
        "input_roles" => ~w(earth_orientation leap_seconds),
        "refines" => "environment.earth_rotation.cio",
        "datasets" => [
          %{
            "ref" =>
              "standard_suite.erfa@sha256:37b728cb3ebdde65fe142ee8e86172bb97faf4f0c2bdb3f189dc460d62372eb5",
            "version" => "1"
          },
          @frames,
          @mission
        ],
        "model" => "iau_2006_2000a_cio",
        "implementation" => "earth_orientation",
        "validation_level" => "validated",
        "covered_regime" =>
          "Isolated CIO transform to ITRF for one PyERFA GCRF state and 25 Orekit EME2000 states at 300 s cadence on 2024-04-12, given the specified EOP.",
        "tolerances" => %{
          "pyerfa_position_km" => 2.0e-8,
          "pyerfa_velocity_km_s" => 2.0e-11,
          "orekit_position_m" => 0.002,
          "orekit_velocity_m_s" => 2.0e-6
        },
        "scope" => %{
          "regions" => [
            %{
              "id" => "pyerfa",
              "evidence" => [%{"source" => @pyerfa, "case" => @pyerfa}],
              "parameters" => %{
                "utc_j2000_s" => 800_000_000,
                "ut1_utc_s" => 0.317,
                "xp_arcsec" => 0.15,
                "yp_arcsec" => -0.27,
                "dx_mas" => 0.22,
                "dy_mas" => -0.14,
                "lod_s" => 0.0013,
                "gcrf_position_km" => [6822.17, -931.65, 1321.57],
                "gcrf_velocity_km_s" => [1.07, 6.55, -2.84]
              },
              "tolerances" => %{"itrf.position_km" => 2.0e-8, "itrf.velocity_km_s" => 2.0e-11}
            },
            %{
              "id" => "orekit",
              "evidence" => [%{"source" => "orekit.itrf_mission", "case" => "frame_only"}],
              "parameters" => %{
                "epoch_utc" => "2024-04-12T12:00:00",
                "step_s" => 300,
                "count" => 25,
                "eop" => "finals2000A Bulletin B",
                "subdaily" => [],
                "eop_sha256" =>
                  "f0fab29c3cebc7464b5b845a3bf12a2ec969bc6baa8205c1019d3da5d1476138",
                "eme2000_reference_output_sha256" =>
                  "6fd74000b3e49dd8e12b1f3b6d6b1d0f541ed9ff383b7821202767007f86e40d"
              },
              "tolerances" => %{"position_norm_m" => 0.002, "velocity_norm_m_s" => 2.0e-6}
            }
          ]
        },
        "evidence" => [
          "ERFA routine vectors support the PyERFA state and Orekit frame-only replay. Peak Orekit residuals are 0.49 mm and 0.87 µm/s at LEO radius."
        ],
        "known_limits" => [
          "Only the specified inputs. No other epochs or radii, EOP interpolation, prediction, zero-EOP defaults or subdaily corrections.",
          "PyERFA differentiates a fixed-offset CIO rotation with LOD. Orekit simple EOP uses a different spin and freezes polar motion."
        ]
      },
      %{
        "id" => "environment.earth_rotation.teme",
        "input_roles" => ~w(earth_orientation leap_seconds),
        "datasets" => [
          %{
            "ref" =>
              "standard_suite.erfa@sha256:37b728cb3ebdde65fe142ee8e86172bb97faf4f0c2bdb3f189dc460d62372eb5",
            "version" => "1"
          },
          %{
            "ref" =>
              "standard_suite.frames@sha256:1b2d914601ecbf0237a70937f0249147f57b70851876772b26c81d598f912b6b",
            "version" => "1"
          },
          %{
            "ref" =>
              "standard_suite.vallado@sha256:5abf813b5720482512dc91fbc675ddb780af3349a3232d7137644bf4fa687552",
            "version" => "1"
          }
        ],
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
        "input_roles" => ~w(leap_seconds),
        "datasets" => [
          %{
            "ref" =>
              "standard_suite.erfa@sha256:37b728cb3ebdde65fe142ee8e86172bb97faf4f0c2bdb3f189dc460d62372eb5",
            "version" => "1"
          },
          %{
            "ref" =>
              "standard_suite.frames@sha256:1b2d914601ecbf0237a70937f0249147f57b70851876772b26c81d598f912b6b",
            "version" => "1"
          }
        ],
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
        "input_roles" => ~w(leap_seconds),
        "datasets" => [
          %{
            "ref" =>
              "standard_suite.erfa@sha256:37b728cb3ebdde65fe142ee8e86172bb97faf4f0c2bdb3f189dc460d62372eb5",
            "version" => "1"
          },
          %{
            "ref" =>
              "standard_suite.frames@sha256:1b2d914601ecbf0237a70937f0249147f57b70851876772b26c81d598f912b6b",
            "version" => "1"
          }
        ],
        "model" => "epoch_scale_conversions",
        "implementation" => "time_scale",
        "validation_level" => "validated",
        "covered_regime" =>
          "Twelve directed scale conversions at JD 2453750.5 plus a fractional day, three UTC leap offsets (2003–2017), 235 TT/TDB dates over 1900–2100 at the geocentre and three Earth sites",
        "tolerances" => %{
          "scale_edge_s" => 1.0e-7,
          "circular_179_s" => 9.3e-6,
          "fairhead_bretagnon_s" => 1.0e-12
        },
        "evidence" => [
          "ERFA split-date conversions and PyERFA dtdb offsets",
          "usno_circular_179_eq_2_6",
          "erfa_dtdb_fairhead_bretagnon_1990"
        ],
        "known_limits" => [
          "Circular 179 is geocentric. Observer corrections require the UT1 day fraction.",
          "Full-series tolerance measures agreement with ERFA. ERFA quotes 3 ns against DE405 over 1950–2050."
        ]
      },
      %{
        "id" => "geometry.wgs84_station",
        "datasets" => [
          %{
            "ref" =>
              "standard_suite.erfa@sha256:37b728cb3ebdde65fe142ee8e86172bb97faf4f0c2bdb3f189dc460d62372eb5",
            "version" => "1"
          },
          %{
            "ref" =>
              "truth.orekit.itrf_eop_mission_baseline@sha256:e25413b0e6e680328a40c8beb848f5dae8fb51e72d667ced49af627c7d7e78ec",
            "version" => "1"
          }
        ],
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
