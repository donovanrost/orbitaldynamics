defmodule Orbital.OrbitData.ValidationRecords do
  @moduledoc """
  Model-validation records for the orbit-data importers.

  Registered through the `:model_validation_providers` application environment key.
  """

  @behaviour Orbital.Assurance.ModelValidation.Provider

  @records %{
    "orbit_data.simple_json" => %{
      "id" => "orbit_data.simple_json",
      "datasets" => [],
      "model" => "simple_json_cartesian_state_estimate_batch",
      "implementation" => "orbit_data.import_simple_json",
      "validation_level" => "artifact_contract",
      "covered_regime" =>
        "operator-supplied Cartesian state estimates already expressed in project units and frames",
      "tolerances" => %{
        "position_km" => "input-preserving adapter, no numerical transformation",
        "velocity_km_s" => "input-preserving adapter, no numerical transformation"
      },
      "evidence" => [
        "unit tests cover normalization, provenance defaults, and invalid state-vector rejection",
        "accepted_planning_state.v1 schema lint checks exported fixture artifacts"
      ],
      "known_limits" => [
        "no hidden unit conversion",
        "no covariance propagation",
        "caller must provide accepted source and quality metadata"
      ]
    },
    "orbit_data.ccsds_opm_kvn" => %{
      "id" => "orbit_data.ccsds_opm_kvn",
      "datasets" => [],
      "model" => "ccsds_opm_kvn_single_object_cartesian_handoff",
      "implementation" => "orbit_data.import_ccsds_opm",
      "validation_level" => "artifact_contract",
      "covered_regime" => "single-object Earth-centered OPM KVN Cartesian state handoff",
      "tolerances" => %{
        "position_km" => "input-preserving adapter, no numerical transformation",
        "velocity_km_s" => "input-preserving adapter, no numerical transformation",
        "epoch_s" => "ISO-8601 parse to seconds since J2000"
      },
      "evidence" => [
        "unit tests cover OPM import/export round trip and unsupported center rejection",
        "unit tests reject duplicate OPM single-value fields instead of silently overwriting them",
        "unit tests preserve OPM spacecraft physical metadata as metadata-only evidence",
        "unit tests import and export complete OPM covariance matrix components as metadata-only evidence",
        "unit tests preserve one OPM MAN_* maneuver metadata block as maneuver_execution_delta evidence",
        "unit tests export and re-import multiple OPM MAN_* maneuver metadata blocks from maneuver_execution_delta evidence"
      ],
      "known_limits" => [
        "single object only",
        "Earth center only",
        "duplicate single-value KVN fields are rejected",
        "EME2000/J2000/ICRF are mapped to earth_inertial_j2000 metadata",
        "OPM spacecraft physical metadata is preserved as metadata-only evidence and is not propagated",
        "OPM covariance matrices are preserved as metadata-only evidence and are not propagated",
        "OPM maneuver metadata is preserved as metadata-only evidence and is not propagated"
      ]
    },
    "orbit_data.ccsds_oem_kvn" => %{
      "id" => "orbit_data.ccsds_oem_kvn",
      "datasets" => [],
      "model" => "ccsds_oem_kvn_single_sample_cartesian_handoff",
      "implementation" => "orbit_data.import_ccsds_oem",
      "validation_level" => "artifact_contract",
      "covered_regime" =>
        "single-object Earth-centered OEM KVN Cartesian ephemeris handoff using one selected sample",
      "tolerances" => %{
        "position_km" => "selected sample is preserved, no interpolation",
        "velocity_km_s" => "selected sample is preserved, no interpolation",
        "epoch_s" => "selected sample ISO-8601 parse to seconds since J2000"
      },
      "evidence" => [
        "unit tests cover first/last sample selection and single-sample OEM export",
        "unit tests reject duplicate OEM single-value fields instead of silently overwriting them",
        "unit tests import and export one OEM covariance block as metadata-only evidence",
        "unit tests reject invalid sample selectors"
      ],
      "known_limits" => [
        "single object only",
        "single selected sample only",
        "duplicate single-value KVN fields are rejected",
        "no interpolation despite OEM interpolation metadata",
        "OEM covariance blocks are preserved as metadata-only evidence and are not propagated"
      ]
    },
    "orbit_data.tle_metadata" => %{
      "id" => "orbit_data.tle_metadata",
      "datasets" => [],
      "model" => "tle_two_line_element_metadata_preflight",
      "implementation" => "orbit_data.inspect_tle",
      "validation_level" => "artifact_contract",
      "covered_regime" => "TLE metadata parsing and preflight validation only",
      "tolerances" => %{
        "checksum" => "exact modulo-10 TLE checksum match",
        "catalog_number" => "line 1 and line 2 catalog numbers must match"
      },
      "evidence" => [
        "unit tests cover checksum validation, catalog-number consistency, and metadata extraction",
        "unit tests preserve TLE mean-motion derivatives and BSTAR drag metadata as metadata-only preflight evidence",
        "unit tests derive TLE mean-element period, altitude, and coarse regime metadata without generating a Cartesian state",
        "unit tests reject multi-object TLE drops as ambiguous metadata preflight input",
        "import_orbit_data/2 tests verify TLE wrappers are rejected as accepted planning-state inputs"
      ],
      "known_limits" => [
        "metadata only",
        "mean-element altitude and regime values are preflight estimates, not SGP4 state outputs",
        "single-object metadata preflight only",
        "requires a separate SGP4 propagation regime before state generation",
        "not interchangeable with accepted_planning_state.v1 Cartesian handoff"
      ]
    }
  }

  @impl true
  def records, do: Map.values(@records)
end
