defmodule Orbital.Replanning.Schema.CampaignStrategyProducedSurfaceResourceProjectionContractsTest do
  use Orbital.Replanning.Schema.CampaignStrategyProducedSurfaceCase, async: true

  alias Orbital.Review.HandoffManifest
  alias Orbital.Replanning.BranchComparisonReport
  alias Orbital.Review.OperatorReview

  test "rejects CampaignStrategy branch comparison priority commitment drift", %{
    strategy: strategy
  } do
    row = Enum.at(strategy["branch_comparison_report"]["rows"], 1)

    put_row = fn artifact, field, value ->
      put_in(
        artifact,
        ["branch_comparison_report", "rows", Access.at(1), field],
        value
      )
    end

    coherent_required_drift =
      strategy
      |> put_row.(
        "priority_commitment_required_target_ids",
        row["priority_commitment_required_target_ids"] ++ ["target_schema_valid_drift"]
      )
      |> put_row.(
        "priority_commitment_required_target_count",
        row["priority_commitment_required_target_count"] + 1
      )

    coherent_satisfied_drift =
      strategy
      |> put_row.(
        "priority_commitment_satisfied_target_ids",
        row["priority_commitment_satisfied_target_ids"] ++ ["target_schema_valid_drift"]
      )
      |> put_row.(
        "priority_commitment_satisfied_target_count",
        row["priority_commitment_satisfied_target_count"] + 1
      )

    coherent_missed_drift =
      strategy
      |> put_row.("priority_commitment_missed_target_ids", ["target_schema_valid_drift"])
      |> put_row.("priority_commitment_missed_target_count", 1)

    invalid_cases = [
      {[
         "priority_commitment_required_target_count",
         "priority_commitment_required_target_ids"
       ], coherent_required_drift},
      {[
         "priority_commitment_satisfied_target_count",
         "priority_commitment_satisfied_target_ids"
       ], coherent_satisfied_drift},
      {[
         "priority_commitment_missed_target_count",
         "priority_commitment_missed_target_ids"
       ], coherent_missed_drift},
      {["priority_commitment_required_target_ids"],
       put_row.(
         strategy,
         "priority_commitment_required_target_ids",
         ["target_schema_valid_drift"]
       )},
      {["priority_commitment_satisfied_target_ids"],
       put_row.(
         strategy,
         "priority_commitment_satisfied_target_ids",
         ["target_schema_valid_drift"]
       )},
      {["priority_commitment_required_observation_count"],
       put_row.(
         strategy,
         "priority_commitment_required_observation_count",
         row["priority_commitment_required_observation_count"] + 1
       )},
      {["priority_commitment_planned_observation_count"],
       put_row.(
         strategy,
         "priority_commitment_planned_observation_count",
         row["priority_commitment_planned_observation_count"] + 1
       )},
      {["priority_commitment_missing_observation_count"],
       put_row.(
         strategy,
         "priority_commitment_missing_observation_count",
         row["priority_commitment_missing_observation_count"] + 1
       )},
      {["priority_commitment_ratio"], put_row.(strategy, "priority_commitment_ratio", 0.99)}
    ]

    for {expected_fields, invalid} <- invalid_cases do
      produced_errors = assert_produced_errors(invalid)

      for field <- expected_fields do
        assert Enum.any?(
                 produced_errors,
                 &(&1["path"] == "$.branch_comparison_report.rows[1].#{field}")
               )
      end
    end
  end

  test "rejects CampaignStrategy branch comparison downlink completion drift", %{
    strategy: strategy
  } do
    row = Enum.at(strategy["branch_comparison_report"]["rows"], 1)

    fields = [
      "downlink_completion_required_contacts",
      "downlink_completion_planned_contacts",
      "downlink_completion_planned_downlink_mb",
      "downlink_completion_ratio"
    ]

    for field <- fields do
      value = row[field]
      drift = if field == "downlink_completion_ratio", do: 0.1, else: value + 1

      invalid =
        put_in(
          strategy,
          ["branch_comparison_report", "rows", Access.at(1), field],
          drift
        )

      produced_errors = assert_produced_errors(invalid)

      assert Enum.any?(
               produced_errors,
               &(&1["path"] == "$.branch_comparison_report.rows[1].#{field}")
             )
    end
  end

  test "rejects CampaignStrategy branch comparison coverage and revisit drift", %{
    strategy: strategy
  } do
    row = Enum.at(strategy["branch_comparison_report"]["rows"], 1)

    for field <- ["coverage_observed_target_count", "revisit_count"] do
      invalid =
        put_in(
          strategy,
          ["branch_comparison_report", "rows", Access.at(1), field],
          row[field] + 1
        )

      produced_errors = assert_produced_errors(invalid)

      assert Enum.any?(
               produced_errors,
               &(&1["path"] == "$.branch_comparison_report.rows[1].#{field}")
             )
    end
  end

  test "rejects CampaignStrategy branch comparison resource impact drift", %{
    strategy: strategy
  } do
    drift_values = %{
      "fuel_margin" => 0.19,
      "power_margin" => 0.1,
      "storage_margin" => 0.17,
      "downlink_capacity_margin" => 0.63,
      "thermal_margin_c" => 1.0,
      "spacecraft_availability" => 0.51,
      "payload_availability" => 0.99,
      "antenna_availability" => 0.99,
      "resource_score_adjustment" => -73.0,
      "fuel_preservation_mode" => true
    }

    for {field, drift} <- drift_values do
      invalid =
        put_in(
          strategy,
          ["branch_comparison_report", "rows", Access.at(1), field],
          drift
        )

      produced_errors = assert_produced_errors(invalid)

      assert Enum.any?(
               produced_errors,
               &(&1["path"] == "$.branch_comparison_report.rows[1].#{field}")
             )
    end
  end

  test "rejects CampaignStrategy branch comparison resource projection summary drift", %{
    rich_strategy: strategy
  } do
    drift_values = %{
      "resource_projection_spacecraft_count" => 2,
      "resource_projection_flow_count" => 4,
      "resource_projection_warning_count" => 3,
      "resource_source_quality_counts" => %{"operator_supplied" => 2},
      "resource_trust_boundary_status_counts" => %{"missing" => 2}
    }

    for {field, drift} <- drift_values do
      invalid =
        put_in(
          strategy,
          ["branch_comparison_report", "rows", Access.at(1), field],
          drift
        )

      produced_errors = assert_produced_errors(invalid)

      assert Enum.any?(
               produced_errors,
               &(&1["path"] == "$.branch_comparison_report.rows[1].#{field}")
             )
    end
  end

  test "rejects CampaignStrategy branch comparison resource projection aggregate drift", %{
    rich_strategy: strategy
  } do
    drift_values = %{
      "projected_storage_margin" => 0.17,
      "projected_storage_remaining_mb" => 1.0,
      "projected_downlink_margin" => 0.63,
      "projected_downlink_remaining_mb" => 1.0,
      "projected_power_margin" => 0.1,
      "projected_storage_overflow_mb" => 1.0,
      "projected_downlink_shortfall_mb" => 1.0,
      "projected_battery_overuse_wh" => 1.0,
      "storage_limited_downlinked_mb" => 1.0,
      "unused_downlink_capacity_mb" => 1.0
    }

    for {field, drift} <- drift_values do
      invalid =
        put_in(
          strategy,
          ["branch_comparison_report", "rows", Access.at(1), field],
          drift
        )

      produced_errors = assert_produced_errors(invalid)

      assert Enum.any?(
               produced_errors,
               &(&1["path"] == "$.branch_comparison_report.rows[1].#{field}")
             )
    end
  end

  test "rejects CampaignStrategy branch comparison resource projection availability drift", %{
    rich_strategy: strategy
  } do
    count_fields = ~w(
      resource_projection_unavailable_spacecraft_count
      resource_projection_payload_unavailable_count
      resource_projection_degraded_payload_unavailable_count
      resource_projection_antenna_unavailable_count
      resource_projection_activity_type_suppressed_count
      resource_projection_activity_type_incompatible_count
    )

    id_fields = ~w(
      resource_projection_unavailable_spacecraft_ids
      resource_projection_payload_unavailable_spacecraft_ids
      resource_projection_degraded_payload_unavailable_spacecraft_ids
      resource_projection_antenna_unavailable_spacecraft_ids
      resource_projection_activity_type_suppressed_spacecraft_ids
      resource_projection_activity_type_incompatible_spacecraft_ids
    )

    drift_values =
      Enum.map(count_fields, &{&1, 1}) ++
        Enum.map(id_fields, &{&1, ["leo_1"]}) ++
        [{"resource_projection_availability_pressure_types", ["payload_unavailable"]}]

    for {field, drift} <- drift_values do
      invalid =
        put_in(
          strategy,
          ["branch_comparison_report", "rows", Access.at(1), field],
          drift
        )

      produced_errors = assert_produced_errors(invalid)

      assert Enum.any?(
               produced_errors,
               &(&1["path"] == "$.branch_comparison_report.rows[1].#{field}")
             )
    end
  end

  test "rejects CampaignStrategy branch comparison resource projection peak drift", %{
    rich_strategy: strategy
  } do
    fields = ~w(
      resource_projection_peak_storage_overflow_mb
      resource_projection_peak_downlink_shortfall_mb
      resource_projection_peak_battery_overuse_wh
      resource_projection_peak_unused_downlink_capacity_mb
    )

    for field <- fields do
      invalid =
        put_in(
          strategy,
          ["branch_comparison_report", "rows", Access.at(1), field],
          1.0
        )

      produced_errors = assert_produced_errors(invalid)

      assert Enum.any?(
               produced_errors,
               &(&1["path"] == "$.branch_comparison_report.rows[1].#{field}")
             )
    end

    coherent =
      strategy
      |> put_in(
        [
          "branches",
          Access.at(1),
          "resource_projection_report",
          "projected_resources",
          Access.at(0),
          "activity_resource_flow",
          Access.at(0),
          "unused_downlink_capacity_mb"
        ],
        1.0
      )
      |> put_in(
        [
          "branch_comparison_report",
          "rows",
          Access.at(1),
          "resource_projection_peak_unused_downlink_capacity_mb"
        ],
        1.0
      )

    coherent =
      put_in(
        coherent,
        ["pareto_frontier_report"],
        BranchComparisonReport.pareto_frontier_report(coherent["branch_comparison_report"])
      )

    coherent =
      Map.put(
        coherent,
        "operator_review_package",
        OperatorReview.from_strategy_artifact(coherent)
      )

    coherent =
      Map.put(
        coherent,
        "scheduler_handoff_manifest",
        HandoffManifest.from_strategy_artifact(coherent)
      )

    assert {:ok, _validation_report} = Orbital.Artifact.Catalog.validate(coherent)
  end

  test "rejects CampaignStrategy branch comparison first resource pressure context drift", %{
    rich_strategy: strategy
  } do
    drift_values = %{
      "first_resource_pressure_activity_id" => "drift",
      "first_resource_pressure_activity_type" => "downlink",
      "first_resource_pressure_kind" => "downlink_shortfall",
      "first_resource_pressure_starts_at_s" => 1.0,
      "first_resource_pressure_direction" => "downlink",
      "first_resource_pressure_ground_station_id" => "drift",
      "first_resource_pressure_station_calendar_entry_id" => "drift",
      "first_resource_pressure_station_calendar_provider_id" => "drift",
      "first_resource_pressure_station_calendar_provider_entry_id" => "drift",
      "first_resource_pressure_station_calendar_directions" => ["downlink"]
    }

    for {field, drift} <- drift_values do
      invalid =
        put_in(
          strategy,
          ["branch_comparison_report", "rows", Access.at(1), field],
          drift
        )

      produced_errors = assert_produced_errors(invalid)

      assert Enum.any?(
               produced_errors,
               &(&1["path"] == "$.branch_comparison_report.rows[1].#{field}")
             )
    end
  end
end
