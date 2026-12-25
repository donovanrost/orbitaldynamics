defmodule Orbital.Events.ValidationRecords do
  @moduledoc """
  Model-validation records for the sampled event detectors.

  Registered through the `:model_validation_providers` application environment key.
  """

  @behaviour Orbital.Assurance.ModelValidation.Provider

  @records %{
    "event.access_windows" => %{
      "id" => "event.access_windows",
      "datasets" => [],
      "model" => "sampled_ground_station_access",
      "implementation" => "access_windows",
      "validation_level" => "analysis",
      "covered_regime" => "spherical Earth LEO visibility examples",
      "tolerances" => %{"event_time_s" => "bounded by output step with linear interpolation"},
      "evidence" => ["unit tests cover visibility grouping and boundary interpolation"],
      "known_limits" => ["no terrain mask", "no refraction model beyond assumption metadata"]
    },
    "event.access_windows.bracketed_bisection" => %{
      "id" => "event.access_windows.bracketed_bisection",
      "datasets" => [
        %{
          "ref" =>
            "truth.orekit.leo_j2_drag_access_eclipse@sha256:9f417e4d0d0b76164aec758b937e0abae924394fb7ac1edee3d4ae4421662960",
          "version" => "1"
        }
      ],
      "model" => "cubic_hermite_bracketed_ground_station_access",
      "implementation" => "access_windows",
      "validation_level" => "analysis",
      "covered_regime" =>
        "spherical Earth LEO visibility examples with one crossing per sampled bracket",
      "tolerances" => %{
        "event_time_s" => "bounded by the final cubic-Hermite interpolated-state root bracket"
      },
      "evidence" => [
        "unit tests compare opt-in bracketed bisection against an analytical spherical-geometry crossing and verify deterministic local bounds",
        "unit tests cover incompatible state metadata, invalid solver options, and bounded non-convergence"
      ],
      "known_limits" => [
        "no terrain mask",
        "no refraction model beyond assumption metadata",
        "opt-in roots solve elevation on cubic-Hermite interpolation between samples, not dense propagator output",
        "one sign-changing root is selected per bracket; multiple crossings inside one sample interval are not resolved",
        "internal analytical comparison only; no external validation or flight-fidelity claim"
      ]
    },
    "event.eclipses" => %{
      "id" => "event.eclipses",
      "datasets" => [
        %{
          "ref" =>
            "truth.orekit.leo_j2_drag_access_eclipse@sha256:9f417e4d0d0b76164aec758b937e0abae924394fb7ac1edee3d4ae4421662960",
          "version" => "1"
        }
      ],
      "model" => "cylindrical_central_body_shadow",
      "implementation" => "eclipses",
      "validation_level" => "analysis",
      "covered_regime" => "Earth-shadow LEO examples with fixed Sun direction",
      "tolerances" => %{"event_time_s" => "bounded by output step with linear interpolation"},
      "evidence" => ["unit tests cover shadow intervals and boundary interpolation"],
      "known_limits" => ["fixed Sun direction", "cylindrical shadow approximation"]
    },
    "event.eclipses.conical" => %{
      "id" => "event.eclipses.conical",
      "datasets" => [
        %{
          "ref" =>
            "truth.event_search_orekit@sha256:3dc3f3d7bfa1a285877a114e08c52fe5c3eb999fc1d75a8e62bfae3103f68ae6",
          "version" => "1"
        }
      ],
      "model" => "finite_sun_spherical_occultation",
      "implementation" => "eclipses",
      "validation_level" => "analysis",
      "covered_regime" =>
        "Geometric Earth and lunar shadow contacts for an Earth-orbiting observer",
      "tolerances" => %{"event_time_s" => "root bracket on dense or cubic Hermite trajectory"},
      "evidence" => ["Orekit finite-Sun contacts on an August 2026 lunar-shadow LEO arc"],
      "known_limits" => [
        "spherical occulters",
        "uniform solar disc",
        "sample-cadence limited discovery"
      ]
    },
    "event.target_visibility" => %{
      "id" => "event.target_visibility",
      "datasets" => [],
      "model" => "sampled_target_visibility",
      "implementation" => "target_visibility",
      "validation_level" => "analysis",
      "covered_regime" => "spherical Earth target visibility examples",
      "tolerances" => %{"event_time_s" => "bounded by output step with linear interpolation"},
      "evidence" => ["unit tests cover target visibility windows and interpolation"],
      "known_limits" => ["no lighting categories", "no terrain or sensor-specific model"]
    },
    "event.ground_track_crossings" => %{
      "id" => "event.ground_track_crossings",
      "datasets" => [],
      "model" => "sampled_geocentric_ground_track_crossing",
      "implementation" => "ground_track_crossings",
      "validation_level" => "analysis",
      "covered_regime" =>
        "manual geocentric latitude/longitude crossing examples with inertial and declared constant-rotation body-fixed frames",
      "tolerances" => %{"event_time_s" => "bounded by output step with linear interpolation"},
      "evidence" => [
        "unit tests cover latitude, longitude, antimeridian, and configured constant-rotation crossings"
      ],
      "known_limits" => [
        "geocentric spherical coordinates",
        "body-fixed mode uses declared constant rotation assumptions",
        "no Earth orientation parameters or time-system conversion"
      ]
    }
  }

  @impl true
  def records, do: Map.values(@records)

  @output_ids %{
    :access_windows => "event.access_windows",
    "access_windows" => "event.access_windows",
    :eclipses => "event.eclipses.conical",
    "eclipses" => "event.eclipses.conical",
    :target_visibility => "event.target_visibility",
    "target_visibility" => "event.target_visibility",
    :ground_track_crossings => "event.ground_track_crossings",
    "ground_track_crossings" => "event.ground_track_crossings"
  }

  @impl true
  def output_ids, do: @output_ids
end
