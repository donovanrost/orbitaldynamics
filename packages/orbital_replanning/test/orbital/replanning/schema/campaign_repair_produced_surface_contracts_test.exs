defmodule Orbital.Replanning.Schema.CampaignRepairProducedSurfaceContractsTest do
  use ExUnit.Case, async: true

  @produced_fields ~w(
    study_id
    source_planner
    change_summary
    preserved_activities
    approval_rule_matches
  )

  setup do
    %{
      repair: read_json!("study_results/leo_constellation_campaign_repair_v2.json"),
      readiness_repair:
        read_json!("study_results/campaign_repair_readiness_source_handoff_v2.json")
    }
  end

  test "validates the complete checked V2 produced surface", context do
    assert {:ok, schema} = Orbital.Artifact.JsonExport.json_schema("campaign_repair.v3")
    declared_fields = schema["properties"] |> Map.keys() |> MapSet.new()

    for artifact <- [context.repair, context.readiness_repair] do
      assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
               Orbital.Artifact.Catalog.validate(artifact)

      assert artifact
             |> Map.keys()
             |> MapSet.new()
             |> MapSet.subset?(declared_fields)
    end
  end

  test "keeps produced-surface fields optional for older repairs", %{repair: repair} do
    artifact =
      repair
      |> Map.drop(@produced_fields)
      |> update_in(
        ["repair_metadata"],
        &Map.drop(&1, [
          "candidate_source",
          "candidate_window_count",
          "repaired_activity_count"
        ])
      )
      |> update_in(["assumptions"], &Map.delete(&1, "candidate_source"))
      |> update_in(
        ["provenance"],
        &Map.drop(&1, ["candidate_source", "source_plan_id"])
      )

    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             Orbital.Artifact.Catalog.validate(artifact)
  end

  test "keeps CandidateRefresh reconciliation reports optional", %{repair: repair} do
    artifact =
      Map.drop(repair, [
        "source_candidate_diff_report",
        "source_candidate_refresh_accepted_planning_state",
        "source_freshness_report"
      ])

    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             Orbital.Artifact.Catalog.validate(artifact)
  end

  test "rejects produced-surface drift", context do
    approval_match = hd(context.repair["approval_rule_matches"])
    moved_activity = hd(context.readiness_repair["activities"])

    invalid_cases = [
      {"$.study_id", Map.put(context.repair, "study_id", "not a stable id")},
      {"$.source_planner", Map.put(context.repair, "source_planner", 2)},
      {"$.change_summary", put_in(context.repair, ["change_summary", "canceled"], 2)},
      {"$.change_summary.canceled", put_in(context.repair, ["change_summary", "canceled"], -1)},
      {"$.repair_metadata.source_plan_id",
       put_in(context.repair, ["repair_metadata", "source_plan_id"], "source:drift")},
      {"$.repair_metadata.delta_count",
       put_in(context.repair, ["repair_metadata", "delta_count"], 2)},
      {"$.repair_metadata.approval_required_count",
       put_in(context.repair, ["repair_metadata", "approval_required_count"], 2)},
      {"$.repair_metadata.candidate_window_count",
       put_in(context.repair, ["repair_metadata", "candidate_window_count"], 2)},
      {"$.repair_metadata.repaired_activity_count",
       put_in(context.repair, ["repair_metadata", "repaired_activity_count"], 2)},
      {"$.repair_metadata.candidate_source.candidate_count",
       put_in(
         context.repair,
         ["source_candidate_diff_report", "refreshed_candidate_count"],
         1
       )},
      {"$.repair_metadata.candidate_source.invalidated_candidate_count",
       put_in(
         context.repair,
         ["source_candidate_diff_report", "invalidated_candidate_count"],
         1
       )},
      {"$.repair_metadata.candidate_source.snapshot_id",
       put_in(
         context.repair,
         ["source_candidate_refresh_accepted_planning_state", "snapshot_id"],
         "ops-snapshot-drift"
       )},
      {"$.repair_metadata.candidate_source.maneuver_execution_delta_count",
       put_in(
         context.repair,
         [
           "source_candidate_refresh_accepted_planning_state",
           "maneuver_execution_delta_count"
         ],
         1
       )},
      {"$.repair_metadata.candidate_source.generated_at",
       put_in(
         context.repair,
         ["source_freshness_report", "generated_at"],
         "2026-05-14T20:24:00Z"
       )},
      {"$.repair_metadata.repair_id",
       put_in(context.repair, ["repair_metadata", "repair_id"], String.duplicate("a", 64))},
      {"$.assumptions.candidate_source",
       put_in(context.repair, ["assumptions", "candidate_source", "candidate_count"], 99)},
      {"$.provenance.candidate_source",
       put_in(context.repair, ["provenance", "candidate_source", "candidate_count"], 99)},
      {"$.provenance.source_plan_id",
       put_in(context.repair, ["provenance", "source_plan_id"], "source:drift")},
      {"$.operator_review_package.source_artifact_id",
       put_in(
         context.repair,
         ["operator_review_package", "source_artifact_id"],
         "repair:drift"
       )},
      {"$.scheduler_handoff_manifest.provenance.source_artifact_id",
       put_in(
         context.repair,
         ["scheduler_handoff_manifest", "provenance", "source_artifact_id"],
         "repair:drift"
       )},
      {"$.scheduler_handoff_manifest.provenance.source_repair_id",
       put_in(
         context.repair,
         ["scheduler_handoff_manifest", "provenance", "source_repair_id"],
         "repair:drift"
       )},
      {"$.preserved_activities",
       Map.put(context.readiness_repair, "preserved_activities", [moved_activity])},
      {"$.approval_rule_matches[0].classification",
       put_in(
         context.repair,
         ["approval_rule_matches", Access.at(0)],
         Map.put(approval_match, "classification", "silently_approved")
       )},
      {"$.approval_rule_matches", Map.put(context.repair, "approval_rule_matches", %{})}
    ]

    for {expected_path, invalid} <- invalid_cases do
      assert {:error, validation_report} = Orbital.Artifact.Catalog.validate(invalid)
      assert Enum.any?(validation_report["errors"], &(&1["path"] == expected_path))
    end
  end

  test "exports every produced-surface field with its runtime type" do
    assert {:ok, schema} = Orbital.Artifact.JsonExport.json_schema("campaign_repair.v3")

    assert get_in(schema, ["properties", "study_id", "type"]) == "string"
    assert get_in(schema, ["properties", "source_planner", "type"]) == "string"
    assert get_in(schema, ["properties", "change_summary", "type"]) == "object"
    assert get_in(schema, ["properties", "preserved_activities", "type"]) == "array"
    assert get_in(schema, ["properties", "approval_rule_matches", "type"]) == "array"
  end

  defp read_json!(path) do
    path
    |> File.read!()
    |> :json.decode()
  end
end
