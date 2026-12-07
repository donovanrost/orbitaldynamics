defmodule Orbital.Replanning.Schema.CampaignRepairResourceProjectionHandoffContractsTest do
  use ExUnit.Case, async: true

  @repair_projection_source "campaign_repair.source_resource_projection_report.projected_resources"

  setup do
    %{
      repair: read_json!("study_results/leo_constellation_campaign_repair_v2.json"),
      readiness_repair:
        read_json!("study_results/campaign_repair_readiness_source_handoff_v2.json")
    }
  end

  test "validates checked Repair resource-projection review handoffs", context do
    for artifact <- [context.repair, context.readiness_repair] do
      assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
               Orbital.Artifact.Catalog.validate(artifact)
    end
  end

  test "keeps additive resource-projection review handoffs optional", %{repair: repair} do
    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             repair
             |> Map.drop(["operator_review_package", "scheduler_handoff_manifest"])
             |> Orbital.Artifact.Catalog.validate()

    review_index = projection_review_index(repair)
    cadence_index = projection_import_index(repair)

    older =
      repair
      |> update_in(
        ["operator_review_package", "rows", Access.at(review_index)],
        &Map.delete(&1, "source_resource_projection")
      )
      |> update_in(
        ["scheduler_handoff_manifest", "rows", Access.at(cadence_index)],
        fn row ->
          row
          |> Map.delete("source_resource_projection")
          |> update_in(["source_review_row"], &Map.delete(&1, "source_resource_projection"))
        end
      )

    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             Orbital.Artifact.Catalog.validate(older)
  end

  test "rejects Repair resource-projection review handoff drift", %{repair: repair} do
    review_index = projection_review_index(repair)
    cadence_index = projection_import_index(repair)

    review_count_drift =
      put_in(
        repair,
        ["operator_review_package", "rows", Access.at(review_index), "source"],
        "campaign_repair.source_resource_projection_flow_summary.projected_resources"
      )

    cadence_count_drift =
      put_in(
        repair,
        [
          "scheduler_handoff_manifest",
          "rows",
          Access.at(cadence_index),
          "source_review_row",
          "source"
        ],
        "campaign_repair.source_resource_projection_flow_summary.projected_resources"
      )

    review_copy_drift =
      update_in(
        repair,
        ["operator_review_package", "rows", Access.at(review_index)],
        &drift_projection_row/1
      )

    cadence_copy_drift =
      update_in(
        repair,
        ["scheduler_handoff_manifest", "rows", Access.at(cadence_index)],
        fn row ->
          row
          |> drift_projection_row()
          |> update_in(["source_review_row"], &drift_projection_row/1)
        end
      )

    invalid_cases = [
      {"$.operator_review_package.rows", review_count_drift},
      {"$.scheduler_handoff_manifest.rows", cadence_count_drift},
      {"$.operator_review_package.rows[#{review_index}].source_resource_projection",
       review_copy_drift},
      {"$.scheduler_handoff_manifest.rows[#{cadence_index}].source_resource_projection",
       cadence_copy_drift},
      {"$.scheduler_handoff_manifest.rows[#{cadence_index}].source_review_row.source_resource_projection",
       cadence_copy_drift}
    ]

    for {expected_path, invalid} <- invalid_cases do
      assert {:error, report} = Orbital.Artifact.Catalog.validate(invalid)
      assert Enum.any?(report["errors"], &(&1["path"] == expected_path))
    end
  end

  defp drift_projection_row(row) do
    row
    |> Map.put("projected_storage_margin", 0.42)
    |> put_in(["source_resource_projection", "projected_storage_margin"], 0.42)
  end

  defp projection_review_index(repair) do
    Enum.find_index(
      get_in(repair, ["operator_review_package", "rows"]),
      &(Map.get(&1, "review_type") == "resource_projection_review" and
          Map.get(&1, "source") == @repair_projection_source)
    )
  end

  defp projection_import_index(repair) do
    Enum.find_index(
      get_in(repair, ["scheduler_handoff_manifest", "rows"]),
      &(Map.get(&1, "source_review_type") == "resource_projection_review" and
          get_in(&1, ["source_review_row", "source"]) == @repair_projection_source)
    )
  end

  defp read_json!(path) do
    path
    |> File.read!()
    |> :json.decode()
  end
end
