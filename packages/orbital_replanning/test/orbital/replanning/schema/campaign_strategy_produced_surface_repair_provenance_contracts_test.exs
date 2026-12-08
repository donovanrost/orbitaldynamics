defmodule Orbital.Replanning.Schema.CampaignStrategyProducedSurfaceRepairProvenanceContractsTest do
  use Orbital.Replanning.Schema.CampaignStrategyProducedSurfaceCase, async: true

  alias Orbital.Replanning.Contracts.CampaignStrategyProducedSurfaceContracts

  test "rejects CampaignStrategy branch comparison repair score evidence drift", %{
    strategy: strategy
  } do
    row = Enum.at(strategy["branch_comparison_report"]["rows"], 1)

    coherent_score_term_count_drift =
      strategy
      |> put_in(
        ["branch_comparison_report", "rows", Access.at(1), "repair_score_term_count"],
        row["repair_score_term_count"] + 1
      )
      |> put_in(
        ["branch_comparison_report", "rows", Access.at(1), "repair_score_term_keys"],
        row["repair_score_term_keys"] ++ ["schema_valid_drift"]
      )

    replacement_score_term_keys =
      ["schema_valid_drift" | tl(row["repair_score_term_keys"])]

    invalid_cases = [
      {"repair_score",
       put_in(
         strategy,
         ["branch_comparison_report", "rows", Access.at(1), "repair_score"],
         row["repair_score"] + 1
       )},
      {"repair_score_term_count", coherent_score_term_count_drift},
      {"repair_score_term_keys",
       put_in(
         strategy,
         ["branch_comparison_report", "rows", Access.at(1), "repair_score_term_keys"],
         replacement_score_term_keys
       )},
      {"repair_activity_score",
       put_in(
         strategy,
         ["branch_comparison_report", "rows", Access.at(1), "repair_activity_score"],
         row["repair_activity_score"] + 1
       )},
      {"repair_schedule_churn_penalty",
       put_in(
         strategy,
         ["branch_comparison_report", "rows", Access.at(1), "repair_schedule_churn_penalty"],
         -1
       )},
      {"repair_schedule_move_penalty",
       put_in(
         strategy,
         ["branch_comparison_report", "rows", Access.at(1), "repair_schedule_move_penalty"],
         -1
       )}
    ]

    for {field, invalid} <- invalid_cases do
      produced_errors = assert_produced_errors(invalid)

      assert Enum.any?(
               produced_errors,
               &(&1["path"] == "$.branch_comparison_report.rows[1].#{field}")
             )
    end
  end

  test "rejects CampaignStrategy branch comparison repair link selection evidence drift", %{
    strategy: strategy
  } do
    row = Enum.at(strategy["branch_comparison_report"]["rows"], 1)

    fields = [
      "repair_link_contact_count",
      "repair_link_selected_contact_count",
      "repair_link_selected_estimated_throughput_mb",
      "repair_link_selected_capacity_adjusted_throughput_mb"
    ]

    for field <- fields do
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

  test "rejects CampaignStrategy branch comparison repair link completion evidence drift" do
    link_capacity_details = %{
      "required_downlink_mb" => 120.0,
      "selected_downlink_shortfall_mb" => 80.0,
      "downlink_requirement_status" => "shortfall",
      "actual_throughput_mb" => 15.0,
      "actual_downlink_completion_ratio" => 0.25,
      "actual_downlink_shortfall_mb" => 105.0,
      "actual_downlink_requirement_status" => "shortfall"
    }

    row =
      link_capacity_details
      |> Map.new(fn {field, value} -> {"repair_link_#{field}", value} end)
      |> Map.put("branch_id", "branch:repair_link")

    artifact = %{
      "branches" => [
        %{
          "branch_id" => "branch:repair_link",
          "repair_result" => %{"link_capacity_report" => link_capacity_details}
        }
      ],
      "branch_comparison_report" => %{"rows" => [row]}
    }

    assert [] == CampaignStrategyProducedSurfaceContracts.validate([], artifact)

    for {field, value} <- link_capacity_details do
      drift = if is_number(value), do: value + 1.0, else: "schema_valid_drift"
      row_field = "repair_link_#{field}"

      invalid =
        put_in(
          artifact,
          ["branch_comparison_report", "rows", Access.at(0), row_field],
          drift
        )

      issues = CampaignStrategyProducedSurfaceContracts.validate([], invalid)

      assert Enum.any?(
               issues,
               &(&1["path"] == "$.branch_comparison_report.rows[0].#{row_field}" and
                   &1["message"] ==
                     "must match the enclosing branch repair link_capacity_report.#{field}")
             )
    end
  end

  test "rejects CampaignStrategy branch comparison repair constraint evidence drift", %{
    strategy: strategy
  } do
    row = Enum.at(strategy["branch_comparison_report"]["rows"], 1)

    invalid_cases = [
      {"repair_constraint_count", row["repair_constraint_count"] + 1},
      {"repair_constraint_row_count", row["repair_constraint_row_count"] + 1},
      {"repair_constraint_status", "warning"},
      {"repair_constraint_pass_count", row["repair_constraint_pass_count"] + 1},
      {"repair_constraint_warning_count", row["repair_constraint_warning_count"] + 1},
      {"repair_constraint_fail_count", row["repair_constraint_fail_count"] + 1},
      {"repair_constraint_failed_ids", ["campaign:schema_valid_drift"]},
      {"repair_constraint_warning_ids", ["campaign:schema_valid_drift"]}
    ]

    for {field, value} <- invalid_cases do
      invalid =
        put_in(
          strategy,
          ["branch_comparison_report", "rows", Access.at(1), field],
          value
        )

      produced_errors = assert_produced_errors(invalid)

      assert Enum.any?(
               produced_errors,
               &(&1["path"] == "$.branch_comparison_report.rows[1].#{field}")
             )
    end
  end

  test "keeps additive CampaignStrategy source provenance copies optional", %{
    strategy: strategy
  } do
    older =
      strategy
      |> update_in(["provenance"], &Map.delete(&1, "source_plan_id"))
      |> update_in(
        ["operator_review_package", "provenance"],
        &Map.delete(&1, "source_plan_id")
      )
      |> update_in(
        ["scheduler_handoff_manifest", "provenance"],
        &Map.delete(&1, "source_plan_id")
      )

    assert {:ok, %{"schema_contract" => "campaign_strategy.v4"}} =
             Orbital.Artifact.Catalog.validate(older)
  end

  test "rejects CampaignStrategy source provenance drift", %{strategy: strategy} do
    invalid_cases = [
      {"$.provenance.source_plan_id",
       put_in(strategy, ["provenance", "source_plan_id"], "campaign_plan:drift")},
      {"$.operator_review_package.provenance.source_plan_id",
       put_in(
         strategy,
         ["operator_review_package", "provenance", "source_plan_id"],
         "campaign_plan:drift"
       )},
      {"$.operator_review_package.provenance.source_planner",
       put_in(
         strategy,
         ["operator_review_package", "provenance", "source_planner"],
         "OrbitalDynamics.CampaignPlanner.Drift"
       )},
      {"$.operator_review_package.provenance.source_plan_generated_at",
       put_in(
         strategy,
         ["operator_review_package", "provenance", "source_plan_generated_at"],
         "2026-05-15T00:00:00Z"
       )},
      {"$.operator_review_package.provenance.source_provenance",
       update_in(
         strategy,
         ["operator_review_package", "provenance", "source_provenance"],
         &Map.put(&1, "run_id", "drift")
       )},
      {"$.scheduler_handoff_manifest.provenance.source_plan_id",
       put_in(
         strategy,
         ["scheduler_handoff_manifest", "provenance", "source_plan_id"],
         "campaign_plan:drift"
       )}
    ]

    for {expected_path, invalid} <- invalid_cases do
      expected_message =
        if expected_path == "$.scheduler_handoff_manifest.provenance.source_plan_id" do
          "must match enclosing CampaignStrategy source_plan_id"
        end

      assert_produced_error(invalid, expected_path, expected_message)
    end
  end

  test "rejects produced-surface drift at nested paths", %{strategy: strategy} do
    invalid =
      strategy
      |> Map.put("source_repair_id", "not a stable id")
      |> put_in(["score_term_report", "schema_contract"], "score_term_report.v0")
      |> put_in(
        ["objective_tradeoff_report", "schema_contract"],
        "objective_tradeoff_report.v0"
      )
      |> put_in(["pareto_frontier_report", "schema_contract"], "pareto_frontier_report.v0")
      |> put_in(
        ["scheduler_handoff_manifest", "schema_contract"],
        "scheduler_handoff_manifest.v0"
      )

    # The derived field checks (types, constants, stable IDs) report together; the replay check
    # of the provenance source count runs only on an artifact that passes them (C5f: the spec
    # skips `semantic_checks` after a primitive failure), so it is asserted on its own below.
    assert {:error, semantic_report} =
             strategy
             |> put_in(["operational_feedback_provenance", "source_count"], 2)
             |> Orbital.Artifact.Catalog.validate()

    assert Enum.any?(
             semantic_report["errors"],
             &(&1["path"] == "$.operational_feedback_provenance.source_count")
           )

    assert {:error, public_validation_report} = Orbital.Artifact.Catalog.validate(invalid)

    expected_paths = [
      "$.source_repair_id",
      "$.score_term_report.schema_contract",
      "$.objective_tradeoff_report.schema_contract",
      "$.pareto_frontier_report.schema_contract",
      "$.scheduler_handoff_manifest.schema_contract"
    ]

    assert public_validation_report["schema_contract"] == "campaign_strategy.v4"
    assert public_validation_report["status"] == "fail"
    assert public_validation_report["warnings"] == []
    assert length(public_validation_report["errors"]) >= length(expected_paths)

    for expected_path <- expected_paths do
      assert Enum.any?(public_validation_report["errors"], &(&1["path"] == expected_path))
    end
  end

  test "exports direct schemas for every produced-surface report" do
    assert {:ok, schema} = Orbital.Artifact.JsonExport.json_schema("campaign_strategy.v4")
    properties = schema["properties"]

    assert properties["source_repair_id"]["type"] == ["string", "null"]

    assert get_in(properties, ["score_term_report", "properties", "schema_contract", "const"]) ==
             "score_term_report.v1"

    assert get_in(properties, [
             "objective_tradeoff_report",
             "properties",
             "schema_contract",
             "const"
           ]) == "objective_tradeoff_report.v1"

    assert get_in(properties, [
             "pareto_frontier_report",
             "properties",
             "schema_contract",
             "const"
           ]) == "pareto_frontier_report.v1"

    assert get_in(properties, [
             "scheduler_handoff_manifest",
             "properties",
             "schema_contract",
             "const"
           ]) == "scheduler_handoff_manifest.v2"

    assert get_in(properties, [
             "operational_feedback_provenance",
             "properties",
             "source_count"
           ]) == %{"minimum" => 0, "type" => "integer"}
  end
end
