defmodule Orbital.Campaign.CandidateRefresh.StationCalendarBuildFilterTest do
  use ExUnit.Case, async: true

  alias Orbital.Campaign.CandidateRefresh
  alias Orbital.Foundation.Epoch
  alias Orbital.Studies.ResultSet

  test "uses mission-state station calendar intervals for branch-local contact filtering" do
    refresh =
      refresh_request()
      |> Map.delete("ground_network")
      |> Map.put("mission_state", %{
        "station_calendar" => [
          %{
            "id" => "mission_state_station_calendar_reserved",
            "station_id" => "equator_prime",
            "availability" => "reserved",
            "starts_at_s" => "280.0",
            "ends_at_s" => "450.0",
            "reservation_id" => "reservation_branch_1",
            "reserved_by" => "ops_team_branch",
            "reservation_status" => "confirmed",
            "reservation_hold_expires_at_s" => "420.0",
            "provenance" => %{"trust_boundary" => "strategy_branch_station_calendar"}
          }
        ]
      })

    artifact =
      result_set()
      |> CandidateRefresh.build(
        candidate_refresh: refresh,
        generated_at: ~U[2026-05-14 00:00:00Z]
      )

    assert Enum.map(artifact["candidate_activities"], & &1["id"]) == [
             "leo_1_observe_target_a_1"
           ]

    assert %{
             "suppressed_candidate_count" => 1,
             "suppressed_candidates" => [
               %{
                 "id" => "leo_1_downlink_equator_prime_1",
                 "suppressed_reason" => "ground_station_reserved",
                 "station_calendar_entry_id" => "mission_state_station_calendar_reserved",
                 "station_calendar_reservation_ids" => ["reservation_branch_1"],
                 "station_calendar_reserved_by" => ["ops_team_branch"],
                 "station_calendar_reservation_statuses" => ["confirmed"],
                 "station_reservation_expires_at_s" => 420.0,
                 "station_calendar_reservation_expires_at_s" => [420.0],
                 "station_calendar_trust_boundary_status" => "declared",
                 "source_station_calendar_entry" => %{
                   "availability" => "reserved",
                   "ground_station_id" => "equator_prime",
                   "reservation_expires_at_s" => 420.0,
                   "provenance" => %{
                     "trust_boundary" => "strategy_branch_station_calendar"
                   }
                 }
               }
             ]
           } = artifact["contact_filter_report"]

    assert {:ok, %{"schema_contract" => "candidate_refresh.v2", "status" => "pass"}} =
             Orbital.Artifact.Catalog.validate(artifact)
  end

  test "uses mission-state station calendar provider lists for contact filtering" do
    refresh =
      refresh_request()
      |> Map.delete("ground_network")
      |> Map.put("mission_state", %{
        "station_calendar_provider" => [
          %{
            "schema_contract" => "station_calendar_provider.v1",
            "provider_id" => "ground_partner_aux",
            "trust_boundary" => "partner_api",
            "entries" => [
              %{
                "id" => "aux_station_available",
                "station_id" => "polar_aux",
                "availability" => "available",
                "starts_at_s" => 0.0,
                "ends_at_s" => 600.0
              }
            ]
          },
          %{
            "schema_contract" => "station_calendar_provider.v1",
            "provider_id" => "ground_partner_primary",
            "trust_boundary" => "partner_api",
            "entries" => [
              %{
                "id" => "primary_downlink_reserved",
                "station_id" => "equator_prime",
                "availability" => "reserved",
                "directions" => ["downlink"],
                "starts_at_s" => "280.0",
                "ends_at_s" => "450.0",
                "reservation_id" => "provider_reservation_1",
                "reserved_by" => "ground_partner_primary",
                "reservation_status" => "confirmed"
              }
            ]
          }
        ]
      })

    artifact =
      result_set()
      |> CandidateRefresh.build(
        candidate_refresh: refresh,
        generated_at: ~U[2026-05-14 00:00:00Z]
      )

    assert Enum.map(artifact["candidate_activities"], & &1["id"]) == [
             "leo_1_observe_target_a_1"
           ]

    assert %{
             "suppressed_candidate_count" => 1,
             "suppressed_candidates" => [
               %{
                 "id" => "leo_1_downlink_equator_prime_1",
                 "suppressed_reason" => "ground_station_reserved",
                 "station_calendar_entry_id" => "primary_downlink_reserved",
                 "station_calendar_provider_id" => "ground_partner_primary",
                 "station_calendar_provider_entry_id" => "primary_downlink_reserved",
                 "station_calendar_reservation_ids" => ["provider_reservation_1"],
                 "station_calendar_reserved_by" => ["ground_partner_primary"],
                 "station_calendar_reservation_statuses" => ["confirmed"],
                 "station_calendar_directions" => ["downlink"],
                 "source_station_calendar_entry" => %{
                   "ground_station_id" => "equator_prime",
                   "provenance" => %{
                     "source" => "station_calendar_provider",
                     "provider_id" => "ground_partner_primary",
                     "trust_boundary" => "partner_api"
                   }
                 }
               }
             ]
           } = artifact["contact_filter_report"]

    assert {:ok, %{"schema_contract" => "candidate_refresh.v2", "status" => "pass"}} =
             Orbital.Artifact.Catalog.validate(artifact)
  end

  test "mission-state station calendar providers take precedence over duplicate direct entries" do
    refresh =
      refresh_request()
      |> Map.delete("ground_network")
      |> Map.put("mission_state", %{
        "station_calendar" => [
          %{
            "id" => "branch_station_entry",
            "station_id" => "equator_prime",
            "availability" => "unavailable",
            "starts_at_s" => "280.0",
            "ends_at_s" => "450.0",
            "provenance" => %{"trust_boundary" => "branch_direct_calendar"}
          }
        ],
        "station_calendar_provider" => [
          %{
            "schema_contract" => "station_calendar_provider.v1",
            "provider_id" => "ground_partner_primary",
            "trust_boundary" => "partner_api",
            "entries" => [
              %{
                "id" => "branch_station_entry",
                "station_id" => "equator_prime",
                "availability" => "available",
                "starts_at_s" => "280.0",
                "ends_at_s" => "450.0"
              }
            ]
          }
        ]
      })

    artifact =
      result_set()
      |> CandidateRefresh.build(
        candidate_refresh: refresh,
        generated_at: ~U[2026-05-14 00:00:00Z]
      )

    assert Enum.map(artifact["candidate_activities"], & &1["id"]) == [
             "leo_1_observe_target_a_1",
             "leo_1_downlink_equator_prime_1"
           ]

    assert %{
             "suppressed_candidate_count" => 0,
             "suppressed_candidates" => []
           } = artifact["contact_filter_report"]

    downlink_allocation =
      Enum.find(
        artifact["contact_allocation_report"]["rows"],
        &(&1["contact_id"] == "leo_1_downlink_equator_prime_1")
      )

    assert %{
             "contact_id" => "leo_1_downlink_equator_prime_1",
             "allocation_status" => "allocated",
             "station_calendar_entry_id" => "branch_station_entry",
             "station_calendar_provider_id" => "ground_partner_primary",
             "station_calendar_provider_entry_id" => "branch_station_entry",
             "station_calendar_trust_boundary_status" => "declared",
             "station_availability" => "available",
             "source_station_calendar_entry" => %{
               "availability" => "available",
               "provenance" => %{
                 "provider_id" => "ground_partner_primary",
                 "trust_boundary" => "partner_api"
               }
             }
           } = downlink_allocation

    refute Map.has_key?(downlink_allocation, "station_calendar_entry_ambiguous")

    assert {:ok, %{"schema_contract" => "candidate_refresh.v2", "status" => "pass"}} =
             Orbital.Artifact.Catalog.validate(artifact)
  end

  test "uses accepted planning-state station calendar intervals for contact filtering" do
    refresh =
      refresh_request()
      |> Map.delete("ground_network")
      |> put_in(["accepted_planning_state", "ground_network"], [])
      |> put_in(["accepted_planning_state", "station_calendar"], [
        %{
          "id" => "accepted_state_downlink_reserved",
          "station_id" => "equator_prime",
          "availability" => "reserved",
          "starts_at_s" => "280.0",
          "ends_at_s" => "450.0",
          "reservation_id" => "accepted_reservation_1",
          "reserved_by" => "ops_team_accepted",
          "reservation_status" => "confirmed",
          "provenance" => %{"trust_boundary" => "accepted_planning_state_calendar"}
        }
      ])

    artifact =
      result_set()
      |> CandidateRefresh.build(
        candidate_refresh: refresh,
        generated_at: ~U[2026-05-14 00:00:00Z]
      )

    assert Enum.map(artifact["candidate_activities"], & &1["id"]) == [
             "leo_1_observe_target_a_1"
           ]

    assert %{
             "suppressed_candidate_count" => 1,
             "suppressed_candidates" => [
               %{
                 "id" => "leo_1_downlink_equator_prime_1",
                 "suppressed_reason" => "ground_station_reserved",
                 "station_calendar_entry_id" => "accepted_state_downlink_reserved",
                 "station_calendar_reservation_ids" => ["accepted_reservation_1"],
                 "station_calendar_reserved_by" => ["ops_team_accepted"],
                 "station_calendar_reservation_statuses" => ["confirmed"],
                 "station_calendar_trust_boundary_status" => "declared",
                 "trust_boundary" => "accepted_planning_state_calendar",
                 "source_station_calendar_entry" => %{
                   "availability" => "reserved",
                   "ground_station_id" => "equator_prime",
                   "provenance" => %{
                     "trust_boundary" => "accepted_planning_state_calendar"
                   }
                 }
               }
             ]
           } = artifact["contact_filter_report"]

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
