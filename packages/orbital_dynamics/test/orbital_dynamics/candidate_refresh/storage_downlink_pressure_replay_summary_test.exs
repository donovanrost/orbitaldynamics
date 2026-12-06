defmodule OrbitalDynamics.CandidateRefresh.StorageDownlinkPressureReplaySummaryTest do
  use ExUnit.Case, async: true

  alias OrbitalDynamics.CandidateRefresh

  test "storage downlink pressure replay summary composes allocation link and projection provenance" do
    refresh = %{
      "source_contact_allocation_report" => %{
        "schema_contract" => "contact_allocation_report.v2",
        "rows" => [
          %{
            "contact_id" => "selected_pack_contact",
            "allocation_status" => "allocated",
            "capacity_pack_status" => "selected_by_reduced_station_capacity_pack",
            "ground_station_id" => "equator_prime",
            "direction" => "Down Link",
            "required_capacity_fraction" => 0.25,
            "required_capacity_fraction_source" => "contact_required_capacity_fraction"
          },
          %{
            "contact_id" => "deferred_contact",
            "allocation_status" => "deferred",
            "capacity_pack_status" => "deferred_by_reduced_station_capacity_pack",
            "ground_station_id" => "equator_prime",
            "direction" => "Down Link",
            "required_capacity_fraction" => 0.35,
            "required_capacity_fraction_source" => "capacity_model"
          }
        ],
        "reduced_capacity_pack_groups" => [
          %{
            "contention_group_id" => "pack_equator_prime",
            "pack_status" => "capacity_limited",
            "selected_contact_ids" => ["selected_pack_contact"],
            "deferred_contact_ids" => ["deferred_contact"]
          }
        ],
        "provenance" => %{"trust_boundary" => "ops_contact_allocation"}
      },
      "source_link_capacity_report" => %{
        "schema_contract" => "link_capacity_report.v2",
        "rows" => [
          %{
            "ground_station_id" => "equator_prime",
            "direction" => "Down Link",
            "capacity_adjusted_throughput_mb" => 65.0,
            "selected_capacity_adjusted_throughput_mb" => 25.0,
            "unused_capacity_adjusted_throughput_mb" => 40.0,
            "actual_throughput_mb" => 12.0,
            "selected_downlink_shortfall_mb" => 12.0,
            "selected_contact_id" => "deferred_contact",
            "downlink_requirement_status" => "selected_shortfall"
          }
        ],
        "provenance" => %{"trust_boundary" => "ops_link_capacity"}
      },
      "source_resource_projection_report" => %{
        "schema_contract" => "resource_projection_report.v2",
        "projected_resources" => [
          %{
            "spacecraft_id" => "leo_1",
            "resource_pressure_status" => "storage_shortfall",
            "resource_pressure_types" => ["storage_shortfall", "downlink_shortfall"],
            "first_resource_pressure_activity_id" => "obs_1",
            "first_resource_pressure_direction" => "Down Link",
            "first_resource_pressure_ground_station_id" => "equator_prime"
          }
        ],
        "resource_pressure_station_calendar_provider_entry_ids_by_type" => %{
          "downlink_shortfall" => ["provider_api_window_1"]
        },
        "resource_pressure_station_calendar_provider_ids_by_type" => %{
          "downlink_shortfall" => ["ops_calendar_api"]
        },
        "resource_pressure_station_calendar_entry_ids_by_type" => %{
          "downlink_shortfall" => ["station_api_window_1"]
        },
        "resource_pressure_source_window_ids_by_type" => %{
          "downlink_shortfall" => ["source_window_1"]
        },
        "resource_pressure_ground_station_ids_by_type" => %{
          "downlink_shortfall" => ["equator_prime"]
        },
        "provenance" => %{"trust_boundary" => "ops_resource_projection"}
      }
    }

    summary = CandidateRefresh.source_report_summary(refresh)
    replay_summary = CandidateRefresh.storage_downlink_pressure_replay_summary(refresh)

    assert OrbitalDynamics.FacadeCompat.candidate_refresh_storage_downlink_pressure_replay_summary(
             refresh
           ) ==
             replay_summary

    assert %{
             "model" =>
               "artifact_only_candidate_refresh_storage_downlink_pressure_replay_summary",
             "source" => "candidate_refresh.source_report_provenance.storage_downlink_pressure",
             "source_report_count" => 3,
             "source_report_row_count" => 4,
             "source_report_families" => [
               "contact_allocation_report",
               "link_capacity_report",
               "resource_projection_report"
             ],
             "source_report_contracts" => [
               "contact_allocation_report.v2",
               "link_capacity_report.v2",
               "resource_projection_report.v2"
             ],
             "source_report_counts_by_family" => %{
               "contact_allocation_report" => 1,
               "link_capacity_report" => 1,
               "resource_projection_report" => 1
             },
             "source_report_row_counts_by_family" => %{
               "contact_allocation_report" => 2,
               "link_capacity_report" => 1,
               "resource_projection_report" => 1
             },
             "source_report_paths" => [
               "source_contact_allocation_report",
               "source_link_capacity_report",
               "source_resource_projection_report"
             ],
             "source_report_counts_by_trust_boundary_status" => %{"declared" => 3},
             "trust_boundaries" => [
               "ops_contact_allocation",
               "ops_link_capacity",
               "ops_resource_projection"
             ],
             "contact_allocation_status_counts" => %{"allocated" => 1, "deferred" => 1},
             "capacity_pack_status_counts" => %{
               "deferred_by_reduced_station_capacity_pack" => 1,
               "selected_by_reduced_station_capacity_pack" => 1
             },
             "capacity_pack_contact_status_counts" => %{
               "deferred_by_reduced_station_capacity_pack" => 1,
               "selected_by_reduced_station_capacity_pack" => 1
             },
             "capacity_pack_required_capacity_fraction" => 0.6,
             "capacity_pack_selected_required_capacity_fraction" => 0.25,
             "capacity_pack_deferred_required_capacity_fraction" => 0.35,
             "capacity_pack_required_capacity_fraction_by_ground_station" => %{
               "equator_prime" => 0.6
             },
             "capacity_pack_required_capacity_fraction_by_status" => %{
               "deferred_by_reduced_station_capacity_pack" => 0.35,
               "selected_by_reduced_station_capacity_pack" => 0.25
             },
             "capacity_pack_required_capacity_fraction_by_direction" => %{"downlink" => 0.6},
             "capacity_pack_selected_required_capacity_fraction_by_ground_station" => %{
               "equator_prime" => 0.25
             },
             "capacity_pack_deferred_required_capacity_fraction_by_ground_station" => %{
               "equator_prime" => 0.35
             },
             "capacity_pack_selected_required_capacity_fraction_by_direction" => %{
               "downlink" => 0.25
             },
             "capacity_pack_deferred_required_capacity_fraction_by_direction" => %{
               "downlink" => 0.35
             },
             "capacity_pack_contact_count" => 2,
             "capacity_pack_contact_ids_by_ground_station" => %{
               "equator_prime" => ["deferred_contact", "selected_pack_contact"]
             },
             "capacity_pack_contact_ids_by_direction" => %{
               "downlink" => ["deferred_contact", "selected_pack_contact"]
             },
             "capacity_pack_contact_ids_by_status" => %{
               "deferred_by_reduced_station_capacity_pack" => ["deferred_contact"],
               "selected_by_reduced_station_capacity_pack" => ["selected_pack_contact"]
             },
             "capacity_pack_selected_contact_ids_by_ground_station" => %{
               "equator_prime" => ["selected_pack_contact"]
             },
             "capacity_pack_deferred_contact_ids_by_ground_station" => %{
               "equator_prime" => ["deferred_contact"]
             },
             "capacity_pack_selected_contact_ids_by_direction" => %{
               "downlink" => ["selected_pack_contact"]
             },
             "capacity_pack_deferred_contact_ids_by_direction" => %{
               "downlink" => ["deferred_contact"]
             },
             "reduced_capacity_packed_contact_ids" => ["selected_pack_contact"],
             "reduced_capacity_deferred_contact_ids" => ["deferred_contact"],
             "reduced_capacity_pack_group_count" => 1,
             "reduced_capacity_pack_status_counts" => %{"capacity_limited" => 1},
             "capacity_pack_group_ids" => ["pack_equator_prime"],
             "capacity_pack_group_ids_by_status" => %{
               "capacity_limited" => ["pack_equator_prime"]
             },
             "required_capacity_fraction_source_counts" => %{
               "capacity_model" => 1,
               "contact_required_capacity_fraction" => 1
             },
             "required_capacity_fraction_contact_ids_by_source" => %{
               "capacity_model" => ["deferred_contact"],
               "contact_required_capacity_fraction" => ["selected_pack_contact"]
             },
             "selected_shortfall_row_count" => 1,
             "actual_shortfall_row_count" => 0,
             "actual_throughput_row_count" => 1,
             "capacity_adjusted_throughput_row_count" => 1,
             "downlink_requirement_status_counts" => %{"selected_shortfall" => 1},
             "capacity_adjusted_throughput_mb_total" => 65.0,
             "selected_capacity_adjusted_throughput_mb_total" => 25.0,
             "unused_capacity_adjusted_throughput_mb_total" => 40.0,
             "capacity_adjusted_throughput_mb_by_ground_station" => %{
               "equator_prime" => 65.0
             },
             "selected_capacity_adjusted_throughput_mb_by_ground_station" => %{
               "equator_prime" => 25.0
             },
             "unused_capacity_adjusted_throughput_mb_by_ground_station" => %{
               "equator_prime" => 40.0
             },
             "capacity_adjusted_throughput_mb_by_direction" => %{
               "downlink" => 65.0
             },
             "selected_capacity_adjusted_throughput_mb_by_direction" => %{
               "downlink" => 25.0
             },
             "unused_capacity_adjusted_throughput_mb_by_direction" => %{
               "downlink" => 40.0
             },
             "direction_counts" => %{"downlink" => 1},
             "contact_ids_by_direction" => %{"downlink" => ["deferred_contact"]},
             "selected_contact_id_counts" => %{"deferred_contact" => 1},
             "actual_throughput_contact_id_counts" => %{},
             "resource_projection_spacecraft_counts" => %{"leo_1" => 1},
             "ground_station_counts" => %{"equator_prime" => 2},
             "resource_pressure_activity_id_counts" => %{"obs_1" => 1},
             "resource_pressure_direction_counts" => %{"downlink" => 1},
             "resource_pressure_activity_ids_by_direction" => %{
               "downlink" => ["obs_1"]
             },
             "resource_pressure_ground_station_ids_by_type" => %{
               "downlink_shortfall" => ["equator_prime"],
               "storage_shortfall" => ["equator_prime"]
             },
             "resource_pressure_source_window_ids_by_type" => %{
               "downlink_shortfall" => ["source_window_1"]
             },
             "resource_pressure_station_calendar_entry_ids_by_type" => %{
               "downlink_shortfall" => ["station_api_window_1"]
             },
             "resource_pressure_station_calendar_provider_ids_by_type" => %{
               "downlink_shortfall" => ["ops_calendar_api"]
             },
             "resource_pressure_station_calendar_provider_entry_ids_by_type" => %{
               "downlink_shortfall" => ["provider_api_window_1"]
             },
             "storage_pressure_status_counts" => %{"storage_shortfall" => 1},
             "storage_pressure_type_counts" => %{"storage_shortfall" => 1},
             "downlink_pressure_status_counts" => %{},
             "downlink_pressure_type_counts" => %{"downlink_shortfall" => 1},
             "branch_local_storage_downlink_pressure" => true,
             "branch_local_storage_pressure" => true,
             "branch_local_downlink_pressure" => true,
             "branch_local_capacity_pack_pressure" => true,
             "branch_local_downlink_shortfall_pressure" => true,
             "branch_local_capacity_adjusted_throughput_pressure" => true,
             "branch_local_actual_throughput_pressure" => true,
             "branch_local_resource_activity_pressure" => true,
             "assumptions" => %{
               "execution_boundary" => "artifact_only_no_refresh_replay_mutation",
               "replay_scope" =>
                 "contact_allocation_link_capacity_resource_projection_source_report_provenance_only",
               "operator_authority" => "not_granted_by_storage_downlink_pressure_replay_summary",
               "contact_allocation" => "not_performed_by_summary",
               "resource_projection" => "not_performed_by_summary",
               "candidate_selection" => "not_performed_by_summary",
               "import_approval" => "not_granted_by_storage_downlink_pressure_replay_summary",
               "scheduler_write" => "not_performed_by_summary",
               "candidate_generation" => "not_performed_by_summary"
             }
           } = replay_summary

    assert summary[
             "source_report_contact_allocation_capacity_pack_selected_contact_ids_by_ground_station"
           ] == %{"equator_prime" => ["selected_pack_contact"]}

    assert summary[
             "source_report_contact_allocation_capacity_pack_selected_contact_ids_by_direction"
           ] == %{"downlink" => ["selected_pack_contact"]}

    assert summary[
             "source_report_contact_allocation_capacity_pack_deferred_contact_ids_by_ground_station"
           ] == %{"equator_prime" => ["deferred_contact"]}

    assert summary[
             "source_report_contact_allocation_capacity_pack_deferred_contact_ids_by_direction"
           ] == %{"downlink" => ["deferred_contact"]}

    assert summary[
             "source_report_contact_allocation_capacity_pack_contact_ids_by_ground_station"
           ] == %{"equator_prime" => ["deferred_contact", "selected_pack_contact"]}

    assert summary[
             "source_report_contact_allocation_capacity_pack_contact_ids_by_direction"
           ] == %{"downlink" => ["deferred_contact", "selected_pack_contact"]}

    assert summary[
             "source_report_resource_projection_resource_pressure_ground_station_ids_by_type"
           ] == %{
             "downlink_shortfall" => ["equator_prime"],
             "storage_shortfall" => ["equator_prime"]
           }

    assert summary[
             "source_report_resource_projection_resource_pressure_direction_counts"
           ] == %{"downlink" => 1}

    assert summary[
             "source_report_resource_projection_resource_pressure_activity_ids_by_direction"
           ] == %{"downlink" => ["obs_1"]}

    assert summary[
             "source_report_resource_projection_resource_pressure_source_window_ids_by_type"
           ] == %{"downlink_shortfall" => ["source_window_1"]}

    assert summary[
             "source_report_resource_projection_resource_pressure_station_calendar_entry_ids_by_type"
           ] == %{"downlink_shortfall" => ["station_api_window_1"]}

    assert summary[
             "source_report_resource_projection_resource_pressure_station_calendar_provider_ids_by_type"
           ] == %{"downlink_shortfall" => ["ops_calendar_api"]}

    assert summary[
             "source_report_resource_projection_resource_pressure_station_calendar_provider_entry_ids_by_type"
           ] == %{"downlink_shortfall" => ["provider_api_window_1"]}

    assert summary[
             "source_report_storage_downlink_pressure_branch_local_storage_downlink_pressure"
           ]

    assert summary["source_report_storage_downlink_pressure_branch_local_downlink_pressure"]

    assert summary[
             "source_report_storage_downlink_pressure_branch_local_capacity_adjusted_throughput_pressure"
           ]

    assert summary[
             "source_report_storage_downlink_pressure_capacity_adjusted_throughput_row_count"
           ] == 1

    assert summary[
             "source_report_storage_downlink_pressure_capacity_adjusted_throughput_mb_by_ground_station"
           ] == %{"equator_prime" => 65.0}

    assert summary[
             "source_report_storage_downlink_pressure_capacity_adjusted_throughput_mb_by_direction"
           ] == %{"downlink" => 65.0}

    assert summary[
             "source_report_storage_downlink_pressure_resource_pressure_station_calendar_provider_ids_by_type"
           ] == %{"downlink_shortfall" => ["ops_calendar_api"]}

    assert summary[
             "source_report_storage_downlink_pressure_resource_pressure_station_calendar_provider_entry_ids_by_type"
           ] == %{"downlink_shortfall" => ["provider_api_window_1"]}

    artifact = %{
      "schema_contract" => "candidate_refresh.v2",
      "provenance" => %{"source_reports" => summary["source_reports"]}
    }

    assert CandidateRefresh.storage_downlink_pressure_replay_summary(artifact) == replay_summary

    assert OrbitalDynamics.FacadeCompat.candidate_refresh_storage_downlink_pressure_replay_summary(
             artifact
           ) ==
             replay_summary
  end
end
