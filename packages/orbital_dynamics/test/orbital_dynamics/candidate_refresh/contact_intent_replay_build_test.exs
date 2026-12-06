defmodule OrbitalDynamics.CandidateRefresh.ContactIntentReplayBuildTest do
  use ExUnit.Case, async: true

  alias OrbitalDynamics.CandidateRefresh
  alias Orbital.Foundation.Epoch
  alias Orbital.Studies.ResultSet
  alias OrbitalDynamics.Schema

  test "replays unavailable source contact intents into ground network state" do
    intent = %{
      "schema_contract" => "contact_intent.v2",
      "id" => "prior_contact_intent_block",
      "activity_id" => "prior_contact_intent_block",
      "activity_type" => "downlink",
      "scenario_id" => "leo_1",
      "ground_station_id" => "equator_prime",
      "direction" => "downlink",
      "starts_at_s" => 250.0,
      "ends_at_s" => 450.0,
      "station_availability" => "maintenance",
      "trust_boundary" => "ground_partner_api"
    }

    artifact =
      result_set()
      |> CandidateRefresh.build(
        candidate_refresh:
          refresh_request()
          |> Map.put("source_contact_intent", intent),
        generated_at: ~U[2026-05-14 00:00:00Z]
      )

    assert Enum.map(artifact["candidate_activities"], & &1["id"]) == [
             "leo_1_observe_target_a_1"
           ]

    assert [
             %{
               "id" => "leo_1_downlink_equator_prime_1",
               "suppressed_reason" => "ground_station_unavailable",
               "trust_boundary" => "ground_partner_api",
               "source_station_calendar_entry" => %{
                 "source_contact_intent" => %{
                   "id" => "prior_contact_intent_block"
                 }
               }
             }
           ] = artifact["contact_filter_report"]["suppressed_candidates"]

    assert {:ok, %{"schema_contract" => "candidate_refresh.v2", "status" => "pass"}} =
             Schema.validate_artifact(artifact)
  end

  test "replays source contact intents from result artifact wrappers" do
    intent = %{
      "schema_contract" => "contact_intent.v2",
      "id" => "prior_contact_intent_capacity",
      "activity_id" => "prior_contact_intent_capacity",
      "activity_type" => "downlink",
      "scenario_id" => "leo_1",
      "ground_station_id" => "equator_prime",
      "direction" => "downlink",
      "starts_at_s" => 250.0,
      "ends_at_s" => 450.0,
      "capacity_fraction" => 0.0,
      "required_capacity_fraction" => 0.35,
      "capacity_pack_required_capacity_fraction" => 99.0
    }

    nested_demand_intent = %{
      "schema_contract" => "contact_intent.v2",
      "id" => "prior_contact_intent_nested_capacity",
      "activity_id" => "prior_contact_intent_nested_capacity",
      "activity_type" => "tracking",
      "scenario_id" => "leo_1",
      "ground_station_id" => "dss_43",
      "direction" => "tracking",
      "starts_at_s" => 500.0,
      "ends_at_s" => 560.0,
      "capacity_model" => %{"station_capacity_requirement" => 0.2}
    }

    wrapper = %{
      "schema_contract" => "result_artifact.v2",
      "contact_intents" => [intent, nested_demand_intent],
      "provenance" => %{"trust_boundary" => "mission_planning"}
    }

    artifact =
      result_set()
      |> CandidateRefresh.build(
        candidate_refresh:
          refresh_request()
          |> Map.put("source_result_artifact", wrapper),
        generated_at: ~U[2026-05-14 00:00:00Z]
      )

    assert Enum.map(artifact["candidate_activities"], & &1["id"]) == [
             "leo_1_observe_target_a_1"
           ]

    assert [
             %{
               "id" => "leo_1_downlink_equator_prime_1",
               "suppressed_reason" => "ground_station_capacity_zero",
               "trust_boundary" => "mission_planning",
               "source_station_calendar_entry" => %{
                 "source_contact_intent" => %{
                   "id" => "prior_contact_intent_capacity",
                   "provenance" => %{"trust_boundary" => "mission_planning"}
                 }
               }
             }
           ] = artifact["contact_filter_report"]["suppressed_candidates"]

    assert %{
             "paths" => [
               "source_result_artifact.contact_intents[0]",
               "source_result_artifact.contact_intents[1]"
             ],
             "contract" => "contact_intent.v2",
             "count" => 2,
             "row_count" => 2,
             "station_feedback_count" => 1,
             "capacity_pack_required_contact_count" => 2,
             "capacity_pack_required_capacity_fraction" => 0.55,
             "capacity_pack_required_capacity_fraction_by_ground_station" => %{
               "dss_43" => 0.2,
               "equator_prime" => 0.35
             },
             "required_capacity_fraction_source_counts" => %{
               "capacity_model" => 1,
               "contact_required_capacity_fraction" => 1
             },
             "required_capacity_fraction_contact_ids_by_source" => %{
               "capacity_model" => ["prior_contact_intent_nested_capacity"],
               "contact_required_capacity_fraction" => ["prior_contact_intent_capacity"]
             },
             "capacity_pack_contact_ids_by_ground_station" => %{
               "dss_43" => ["prior_contact_intent_nested_capacity"],
               "equator_prime" => ["prior_contact_intent_capacity"]
             },
             "trust_boundary_status" => "declared",
             "trust_boundaries" => ["mission_planning"]
           } = get_in(artifact, ["provenance", "source_reports", "contact_intent"])

    assert {:ok, %{"schema_contract" => "candidate_refresh.v2", "status" => "pass"}} =
             Schema.validate_artifact(artifact)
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
