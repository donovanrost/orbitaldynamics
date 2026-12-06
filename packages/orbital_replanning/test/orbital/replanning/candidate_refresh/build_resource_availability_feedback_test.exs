defmodule Orbital.Replanning.CandidateRefresh.BuildResourceAvailabilityFeedbackTest do
  use ExUnit.Case, async: true

  alias Orbital.Review.HandoffManifest
  alias Orbital.Campaign.CandidateRefresh
  alias Orbital.Foundation.Epoch
  alias Orbital.Review.OperatorReview
  alias Orbital.Studies.ResultSet

  test "applies resource availability feedback to refreshed resource summaries" do
    refresh =
      refresh_request()
      |> put_in(["operational_feedback"], %{
        "resource_availability_overrides" => %{
          "sat_1" => %{"payload_available" => "0"}
        }
      })

    artifact =
      result_set()
      |> CandidateRefresh.build(
        candidate_refresh: refresh,
        generated_at: ~U[2026-05-14 00:00:00Z]
      )

    assert Enum.map(artifact["candidate_activities"], & &1["id"]) == [
             "leo_1_downlink_equator_prime_1"
           ]

    assert Enum.any?(
             artifact["resource_summaries"],
             &(&1["spacecraft_id"] == "sat_1" and &1["payload_available"] == false and
                 &1["source_quality"] == "operational_feedback" and
                 get_in(&1, ["provenance", "resource_feedback_source"]) ==
                   "operational_feedback" and
                 get_in(&1, ["provenance", "trust_boundary"]) == "operational_feedback")
           )

    assert [
             %{
               "id" => "leo_1_observe_target_a_1",
               "spacecraft_id" => "sat_1",
               "suppressed_reason" => "payload_unavailable",
               "resource_blocking_dimension" => "payload",
               "resource_source_quality" => "operational_feedback",
               "resource_trust_boundary" => "operational_feedback",
               "resource_trust_boundary_status" => "declared"
             }
           ] = artifact["resource_filter_report"]["suppressed_candidates"]

    assert artifact["resource_filter_report"]["resource_trust_boundary_status_counts"] == %{
             "declared" => 1,
             "missing" => 1
           }

    assert {:ok, %{"schema_contract" => "candidate_refresh.v2", "status" => "pass"}} =
             Orbital.Artifact.Catalog.validate(artifact)
  end

  test "applies JSON-style boolean availability feedback before resource filtering" do
    refresh =
      refresh_request()
      |> put_in(["operational_feedback"], %{
        "resource_availability_overrides" => %{
          "sat_1" => %{
            "payload_available" => "false",
            "antenna_available" => "false",
            "degraded" => "true"
          }
        }
      })

    artifact =
      result_set()
      |> CandidateRefresh.build(
        candidate_refresh: refresh,
        generated_at: ~U[2026-05-14 00:00:00Z]
      )

    assert artifact["candidate_activities"] == []

    assert Enum.any?(
             artifact["resource_summaries"],
             &(&1["spacecraft_id"] == "sat_1" and &1["payload_available"] == false and
                 &1["antenna_available"] == false and &1["degraded"] == true and
                 &1["source_quality"] == "operational_feedback" and
                 get_in(&1, ["provenance", "resource_feedback_source"]) ==
                   "operational_feedback")
           )

    assert [
             %{
               "id" => "leo_1_observe_target_a_1",
               "spacecraft_id" => "sat_1",
               "suppressed_reason" => "payload_unavailable",
               "resource_blocking_dimension" => "payload",
               "payload_available" => false,
               "degraded" => true,
               "resource_source_quality" => "operational_feedback"
             },
             %{
               "id" => "leo_1_downlink_equator_prime_1",
               "spacecraft_id" => "sat_1",
               "suppressed_reason" => "antenna_unavailable",
               "resource_blocking_dimension" => "antenna",
               "antenna_available" => false,
               "degraded" => true,
               "resource_source_quality" => "operational_feedback"
             }
           ] = artifact["resource_filter_report"]["suppressed_candidates"]

    assert {:ok, %{"schema_contract" => "candidate_refresh.v2", "status" => "pass"}} =
             Orbital.Artifact.Catalog.validate(artifact)
  end

  test "applies provider status-word availability feedback before resource filtering" do
    refresh =
      refresh_request()
      |> put_in(["operational_feedback"], %{
        "resource_availability_overrides" => %{
          "sat_1" => %{
            "payload_status" => "Maintenance",
            "antenna_status" => "Outage"
          }
        }
      })

    artifact =
      result_set()
      |> CandidateRefresh.build(
        candidate_refresh: refresh,
        generated_at: ~U[2026-05-14 00:00:00Z]
      )

    assert artifact["candidate_activities"] == []

    assert Enum.any?(
             artifact["resource_summaries"],
             &(&1["spacecraft_id"] == "sat_1" and &1["payload_available"] == false and
                 &1["antenna_available"] == false and
                 &1["source_quality"] == "operational_feedback")
           )

    assert [
             %{
               "id" => "leo_1_observe_target_a_1",
               "spacecraft_id" => "sat_1",
               "suppressed_reason" => "payload_unavailable",
               "payload_available" => false
             },
             %{
               "id" => "leo_1_downlink_equator_prime_1",
               "spacecraft_id" => "sat_1",
               "suppressed_reason" => "antenna_unavailable",
               "antenna_available" => false
             }
           ] = artifact["resource_filter_report"]["suppressed_candidates"]

    assert {:ok, %{"schema_contract" => "candidate_refresh.v2", "status" => "pass"}} =
             Orbital.Artifact.Catalog.validate(artifact)
  end

  test "applies resource availability feedback activity-type constraints before filtering" do
    refresh =
      refresh_request()
      |> put_in(["operational_feedback"], %{
        "resource_availability_overrides" => %{
          "sat_1" => %{
            "suppressed_activity_types" => [:observe],
            "incompatible_activity_types" => "downlink"
          }
        }
      })

    artifact =
      result_set()
      |> CandidateRefresh.build(
        candidate_refresh: refresh,
        generated_at: ~U[2026-05-14 00:00:00Z]
      )

    assert artifact["candidate_activities"] == []

    assert Enum.any?(
             artifact["resource_summaries"],
             &(&1["spacecraft_id"] == "sat_1" and
                 &1["suppressed_activity_types"] == ["observe"] and
                 &1["incompatible_activity_types"] == ["downlink"] and
                 &1["source_quality"] == "operational_feedback" and
                 get_in(&1, ["provenance", "resource_feedback_source"]) ==
                   "operational_feedback")
           )

    assert [
             %{
               "id" => "leo_1_observe_target_a_1",
               "spacecraft_id" => "sat_1",
               "suppressed_reason" => "activity_type_suppressed_by_resource_summary",
               "resource_blocking_dimension" => "activity_type",
               "suppressed_activity_types" => ["observe"],
               "resource_source_quality" => "operational_feedback"
             },
             %{
               "id" => "leo_1_downlink_equator_prime_1",
               "spacecraft_id" => "sat_1",
               "suppressed_reason" => "activity_type_incompatible_with_resource_summary",
               "resource_blocking_dimension" => "activity_type",
               "incompatible_activity_types" => ["downlink"],
               "resource_source_quality" => "operational_feedback"
             }
           ] = artifact["resource_filter_report"]["suppressed_candidates"]

    assert {:ok, %{"schema_contract" => "candidate_refresh.v2", "status" => "pass"}} =
             Orbital.Artifact.Catalog.validate(artifact)
  end

  test "resource feedback summaries preserve declared feedback trust boundary" do
    refresh =
      refresh_request()
      |> put_in(["operational_feedback"], %{
        "trust_boundary" => "cadence_operational_feedback",
        "resource_availability_overrides" => %{
          "sat_1" => %{"payload_available" => false}
        }
      })

    artifact =
      result_set()
      |> CandidateRefresh.build(
        candidate_refresh: refresh,
        generated_at: ~U[2026-05-14 00:00:00Z]
      )

    assert Enum.any?(
             artifact["resource_summaries"],
             &(&1["spacecraft_id"] == "sat_1" and &1["payload_available"] == false and
                 &1["source_quality"] == "operational_feedback" and
                 get_in(&1, ["provenance", "resource_feedback_source"]) ==
                   "operational_feedback" and
                 get_in(&1, ["provenance", "trust_boundary"]) ==
                   "cadence_operational_feedback")
           )

    assert [
             %{
               "id" => "leo_1_observe_target_a_1",
               "suppressed_reason" => "payload_unavailable",
               "resource_source_quality" => "operational_feedback",
               "resource_trust_boundary" => "cadence_operational_feedback",
               "resource_trust_boundary_status" => "declared"
             }
           ] = artifact["resource_filter_report"]["suppressed_candidates"]

    review = OperatorReview.from_candidate_refresh_artifact(artifact)

    assert Enum.any?(
             review["rows"],
             &(&1["review_type"] == "resource_suppression" and
                 &1["resource_trust_boundary"] == "cadence_operational_feedback" and
                 get_in(&1, ["source_resource_suppression", "resource_trust_boundary"]) ==
                   "cadence_operational_feedback")
           )

    manifest = HandoffManifest.from_candidate_refresh_artifact(artifact)

    assert Enum.any?(
             manifest["rows"],
             &(&1["import_action"] == "review_resource_suppression" and
                 &1["resource_trust_boundary"] == "cadence_operational_feedback" and
                 get_in(&1, ["source_resource_suppression", "resource_trust_boundary"]) ==
                   "cadence_operational_feedback")
           )

    assert {:ok, %{"schema_contract" => "candidate_refresh.v2", "status" => "pass"}} =
             Orbital.Artifact.Catalog.validate(artifact)

    assert {:ok, %{"schema_contract" => "operator_review_package.v2", "status" => "pass"}} =
             Orbital.Artifact.Catalog.validate(review)

    assert {:ok, %{"schema_contract" => "scheduler_handoff_manifest.v2", "status" => "pass"}} =
             Orbital.Artifact.Catalog.validate(manifest)
  end

  test "applies degraded resource availability feedback before resource filtering" do
    refresh =
      refresh_request()
      |> put_in(["operational_feedback"], %{
        "resource_availability_overrides" => %{
          "sat_1" => %{"mode" => "degraded"}
        }
      })

    artifact =
      result_set()
      |> CandidateRefresh.build(
        candidate_refresh: refresh,
        generated_at: ~U[2026-05-14 00:00:00Z]
      )

    assert Enum.map(artifact["candidate_activities"], & &1["id"]) == [
             "leo_1_downlink_equator_prime_1"
           ]

    assert Enum.any?(
             artifact["resource_summaries"],
             &(&1["spacecraft_id"] == "sat_1" and &1["mode"] == "degraded" and
                 &1["degraded"] == true and
                 &1["source_quality"] == "operational_feedback" and
                 get_in(&1, ["provenance", "resource_feedback_source"]) ==
                   "operational_feedback" and
                 get_in(&1, ["provenance", "trust_boundary"]) == "operational_feedback")
           )

    assert [
             %{
               "id" => "leo_1_observe_target_a_1",
               "spacecraft_id" => "sat_1",
               "suppressed_reason" => "spacecraft_degraded_payload_unavailable",
               "resource_blocking_dimension" => "spacecraft_health",
               "degraded" => true,
               "resource_source_quality" => "operational_feedback",
               "resource_trust_boundary" => "operational_feedback",
               "resource_trust_boundary_status" => "declared"
             }
           ] = artifact["resource_filter_report"]["suppressed_candidates"]

    assert {:ok, %{"schema_contract" => "candidate_refresh.v2", "status" => "pass"}} =
             Orbital.Artifact.Catalog.validate(artifact)
  end

  test "applies spacecraft unavailable feedback before resource filtering" do
    refresh =
      refresh_request()
      |> put_in(["operational_feedback"], %{
        "resource_availability_overrides" => %{
          "sat_1" => %{"spacecraft_availability" => "false"}
        }
      })

    artifact =
      result_set()
      |> CandidateRefresh.build(
        candidate_refresh: refresh,
        generated_at: ~U[2026-05-14 00:00:00Z]
      )

    assert artifact["candidate_activities"] == []

    assert Enum.any?(
             artifact["resource_summaries"],
             &(&1["spacecraft_id"] == "sat_1" and &1["payload_available"] == false and
                 &1["antenna_available"] == false and &1["degraded"] == true and
                 &1["spacecraft_available"] == false and
                 &1["source_quality"] == "operational_feedback" and
                 get_in(&1, ["provenance", "trust_boundary"]) == "operational_feedback")
           )

    assert [
             %{
               "id" => "leo_1_observe_target_a_1",
               "spacecraft_id" => "sat_1",
               "suppressed_reason" => "spacecraft_unavailable",
               "resource_blocking_dimension" => "spacecraft_health",
               "spacecraft_available" => false,
               "payload_available" => false,
               "degraded" => true,
               "resource_source_quality" => "operational_feedback"
             },
             %{
               "id" => "leo_1_downlink_equator_prime_1",
               "spacecraft_id" => "sat_1",
               "suppressed_reason" => "spacecraft_unavailable",
               "resource_blocking_dimension" => "spacecraft_health",
               "spacecraft_available" => false,
               "antenna_available" => false,
               "degraded" => true,
               "resource_source_quality" => "operational_feedback"
             }
           ] = artifact["resource_filter_report"]["suppressed_candidates"]

    assert {:ok, %{"schema_contract" => "candidate_refresh.v2", "status" => "pass"}} =
             Orbital.Artifact.Catalog.validate(artifact)

    review = OperatorReview.from_candidate_refresh_artifact(artifact)

    assert [
             %{
               "review_type" => "resource_suppression",
               "suppressed_reason" => "spacecraft_unavailable",
               "resource_blocking_dimension" => "spacecraft_health",
               "spacecraft_available" => false,
               "source_resource_suppression" => %{
                 "suppressed_reason" => "spacecraft_unavailable",
                 "spacecraft_available" => false
               }
             },
             %{
               "review_type" => "resource_suppression",
               "suppressed_reason" => "spacecraft_unavailable",
               "resource_blocking_dimension" => "spacecraft_health",
               "spacecraft_available" => false
             }
           ] =
             review["rows"]
             |> Enum.filter(&(&1["review_type"] == "resource_suppression"))
             |> Enum.sort_by(& &1["activity_id"])

    manifest = HandoffManifest.from_candidate_refresh_artifact(artifact)

    assert [
             %{
               "import_action" => "review_resource_suppression",
               "suppressed_reason" => "spacecraft_unavailable",
               "resource_blocking_dimension" => "spacecraft_health",
               "spacecraft_available" => false,
               "source_resource_suppression" => %{
                 "suppressed_reason" => "spacecraft_unavailable",
                 "spacecraft_available" => false
               }
             },
             %{
               "import_action" => "review_resource_suppression",
               "suppressed_reason" => "spacecraft_unavailable",
               "resource_blocking_dimension" => "spacecraft_health",
               "spacecraft_available" => false
             }
           ] =
             manifest["rows"]
             |> Enum.filter(&(&1["import_action"] == "review_resource_suppression"))
             |> Enum.sort_by(& &1["activity_id"])
  end

  test "merges availability override alias with canonical resource availability feedback" do
    refresh =
      refresh_request()
      |> put_in(["operational_feedback"], %{
        "resource_availability_overrides" => %{},
        "availability_overrides" => %{
          "sat_1" => %{"payload_available" => false}
        }
      })

    artifact =
      result_set()
      |> CandidateRefresh.build(
        candidate_refresh: refresh,
        generated_at: ~U[2026-05-14 00:00:00Z]
      )

    assert Enum.any?(
             artifact["resource_summaries"],
             &(&1["spacecraft_id"] == "sat_1" and &1["payload_available"] == false and
                 &1["source_quality"] == "operational_feedback")
           )

    assert [
             %{
               "id" => "leo_1_observe_target_a_1",
               "suppressed_reason" => "payload_unavailable"
             }
           ] = artifact["resource_filter_report"]["suppressed_candidates"]

    assert {:ok, %{"schema_contract" => "candidate_refresh.v2", "status" => "pass"}} =
             Orbital.Artifact.Catalog.validate(artifact)
  end

  test "canonicalizes struct-style availability feedback flags before resource filtering" do
    refresh =
      refresh_request()
      |> put_in(["operational_feedback"], %{
        "availability_overrides" => %{
          "sat_1" => %{payload_available?: false}
        }
      })

    artifact =
      result_set()
      |> CandidateRefresh.build(
        candidate_refresh: refresh,
        generated_at: ~U[2026-05-14 00:00:00Z]
      )

    assert Enum.any?(
             artifact["resource_summaries"],
             &(&1["spacecraft_id"] == "sat_1" and &1["payload_available"] == false and
                 not Map.has_key?(&1, "payload_available?"))
           )

    assert [
             %{
               "id" => "leo_1_observe_target_a_1",
               "suppressed_reason" => "payload_unavailable"
             }
           ] = artifact["resource_filter_report"]["suppressed_candidates"]

    assert {:ok, %{"schema_contract" => "candidate_refresh.v2", "status" => "pass"}} =
             Orbital.Artifact.Catalog.validate(artifact)
  end

  defp result_set do
    ResultSet.new!(%{
      study_id: :candidate_refresh_demo,
      trajectory_results: [],
      event_results: [
        %{
          scenario_id: :leo_1,
          event_type: :target_visibility,
          events: [
            %{
              type: :target_visibility,
              starts_at: Epoch.new!(120.0, :tdb),
              ends_at: Epoch.new!(240.0, :tdb),
              metadata: %{
                target_id: :target_a,
                target_priority: 1.0,
                max_elevation_deg: 80.0,
                minimum_elevation_deg: 10.0,
                sample_count: 3,
                interpolation: :linear_sample_crossing,
                boundary_refinement: :target_visibility_linear_margin_interpolation,
                start_boundary: :clipped_start,
                end_boundary: :visibility_end,
                start_boundary_detail: %{
                  boundary: :clipped_start,
                  interpolation: :clipped_to_sample,
                  interpolation_fraction: 0.0,
                  sample_index: 1,
                  elevation_deg: 80.0,
                  root_solved: false,
                  confidence: :bounded_by_sample_cadence
                },
                end_boundary_detail: %{
                  edge: :end,
                  boundary: :visibility_end,
                  interpolation: :linear_sample_crossing,
                  interpolation_fraction: 0.5,
                  before_sample_index: 4,
                  after_sample_index: 5,
                  before_elevation_deg: 20.0,
                  after_elevation_deg: 0.0,
                  minimum_elevation_deg: 10.0,
                  root_solved: false,
                  confidence: :bounded_by_sample_cadence
                },
                event_timing_policy: :sampled_state_linear_boundary,
                event_detector: :target_visibility,
                event_time_tolerance_s: 60.0,
                max_sample_step_s: 60.0,
                confidence: :bounded_by_sample_cadence
              }
            }
          ],
          source: %{target_id: :target_a}
        },
        %{
          scenario_id: :leo_1,
          event_type: :ground_station_access,
          events: [
            %{
              type: :ground_station_access,
              starts_at: Epoch.new!(300.0, :tdb),
              ends_at: Epoch.new!(420.0, :tdb),
              metadata: %{
                max_elevation_deg: 70.0,
                minimum_elevation_deg: 5.0,
                sample_count: 4,
                interpolation: :linear_sample_crossing,
                boundary_refinement: :aos_los_linear_margin_interpolation,
                start_boundary: :aos,
                end_boundary: :los,
                start_boundary_detail: %{
                  edge: :start,
                  boundary: :aos,
                  interpolation: :linear_sample_crossing,
                  interpolation_fraction: 0.25,
                  before_sample_index: 2,
                  after_sample_index: 3,
                  before_elevation_deg: 0.0,
                  after_elevation_deg: 20.0,
                  minimum_elevation_deg: 5.0,
                  root_solved: false,
                  confidence: :bounded_by_sample_cadence
                },
                end_boundary_detail: %{
                  edge: :end,
                  boundary: :los,
                  interpolation: :linear_sample_crossing,
                  interpolation_fraction: 0.75,
                  before_sample_index: 4,
                  after_sample_index: 5,
                  before_elevation_deg: 20.0,
                  after_elevation_deg: 0.0,
                  minimum_elevation_deg: 5.0,
                  root_solved: false,
                  confidence: :bounded_by_sample_cadence
                },
                event_timing_policy: :sampled_state_linear_boundary,
                event_detector: :access_windows,
                event_time_tolerance_s: 60.0,
                max_sample_step_s: 60.0,
                confidence: :bounded_by_sample_cadence
              }
            }
          ],
          source: %{ground_station_id: :equator_prime}
        },
        %{
          scenario_id: :other,
          event_type: :eclipse,
          events: [
            %{
              type: :eclipse,
              starts_at: Epoch.new!(120.0, :tdb),
              ends_at: Epoch.new!(240.0, :tdb),
              metadata: %{sample_count: 3}
            }
          ],
          source: %{shadow_model: :cylindrical_central_body_shadow}
        }
      ],
      errors: [],
      assumptions: %{propagator: Orbital.Astro.Propagators.TwoBody, outputs: [:access_windows]},
      metadata: %{}
    })
  end

  defp refresh_request do
    %{
      "accepted_planning_state" => %{
        "snapshot_id" => "ops-state-1",
        "accepted_at" => "2026-05-14T00:00:00Z",
        "spacecraft_states" => [%{"spacecraft_id" => "sat_1", "scenario_id" => "leo_1"}],
        "maneuver_execution_deltas" => [],
        "source" => %{"system" => "cadence"},
        "quality" => %{"level" => "accepted"},
        "provenance" => %{"created_by" => "test"}
      },
      "current_epoch_s" => 0.0,
      "remaining_horizon" => %{
        "starts_at_s" => 0.0,
        "ends_at_s" => 600.0,
        "output_step_s" => 60.0
      },
      "targets" => [%{"id" => "target_a", "priority" => 2.0}],
      "constraints" => %{"avoid_eclipse" => true, "min_activity_duration_s" => 60.0},
      "scoring_policy" => %{
        "target_value_weight" => 1.0,
        "contact_value_weight" => 0.5,
        "downlink_rate_mb_s" => 3.0
      },
      "model_assumptions" => %{"refresh_level" => "sampled_v1"},
      "resource_summaries" => [
        %{
          "spacecraft_id" => "leo_1",
          "fuel_margin" => 0.9,
          "storage_capacity_mb" => 1000.0,
          "storage_used_mb" => 200.0
        }
      ],
      "prior_candidate_activities" => [
        %{
          "id" => "stale_observe",
          "type" => "observe",
          "scenario_id" => "leo_1",
          "starts_at_s" => 10.0,
          "ends_at_s" => 20.0
        }
      ]
    }
  end
end
