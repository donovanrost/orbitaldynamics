defmodule Orbital.Replanning.Schema.CampaignRepairQualityGateHandoffContractsTest do
  use ExUnit.Case, async: true

  @repair_quality_gate_source "campaign_repair.source_quality_gate_report.rows"

  setup do
    %{
      repair: read_json!("study_results/leo_constellation_campaign_repair_v2.json"),
      readiness_repair:
        read_json!("study_results/campaign_repair_readiness_source_handoff_v2.json")
    }
  end

  test "validates checked Repair quality-gate review handoffs", context do
    for artifact <- [context.repair, context.readiness_repair] do
      assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
               Orbital.Artifact.Catalog.validate(artifact)
    end
  end

  test "keeps additive quality-gate review handoffs optional", %{readiness_repair: repair} do
    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             repair
             |> Map.drop(["operator_review_package", "scheduler_handoff_manifest"])
             |> Orbital.Artifact.Catalog.validate()

    review_index = gate_review_index(repair)
    cadence_index = gate_import_index(repair)

    older =
      repair
      |> update_in(
        ["operator_review_package", "rows", Access.at(review_index)],
        &Map.delete(&1, "source_quality_gate_row")
      )
      |> update_in(
        ["scheduler_handoff_manifest", "rows", Access.at(cadence_index)],
        fn row ->
          row
          |> Map.delete("source_quality_gate_row")
          |> update_in(["source_review_row"], &Map.delete(&1, "source_quality_gate_row"))
        end
      )

    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             Orbital.Artifact.Catalog.validate(older)
  end

  test "rejects Repair quality-gate review handoff drift", %{readiness_repair: repair} do
    review_index = gate_review_index(repair)
    cadence_index = gate_import_index(repair)

    review_count_drift =
      put_in(
        repair,
        ["operator_review_package", "rows", Access.at(review_index), "source"],
        "campaign_repair.quality_gate_report.rows"
      )

    cadence_count_drift =
      update_in(
        repair,
        ["scheduler_handoff_manifest", "rows", Access.at(cadence_index)],
        fn row ->
          row
          |> Map.put("source", "campaign_repair.quality_gate_report.rows")
          |> put_in(["source_review_row", "source"], "campaign_repair.quality_gate_report.rows")
        end
      )

    review_copy_drift =
      update_in(
        repair,
        ["operator_review_package", "rows", Access.at(review_index), "source_quality_gate_row"],
        &Map.put(&1, "rank", 99)
      )

    cadence_copy_drift =
      update_in(
        repair,
        ["scheduler_handoff_manifest", "rows", Access.at(cadence_index)],
        fn row ->
          row
          |> update_in(["source_quality_gate_row"], &Map.put(&1, "rank", 99))
          |> update_in(
            ["source_review_row", "source_quality_gate_row"],
            &Map.put(&1, "rank", 99)
          )
        end
      )

    invalid_cases = [
      {"$.operator_review_package.rows", review_count_drift},
      {"$.scheduler_handoff_manifest.rows", cadence_count_drift},
      {"$.operator_review_package.rows[#{review_index}].source_quality_gate_row",
       review_copy_drift},
      {"$.scheduler_handoff_manifest.rows[#{cadence_index}].source_quality_gate_row",
       cadence_copy_drift},
      {"$.scheduler_handoff_manifest.rows[#{cadence_index}].source_review_row.source_quality_gate_row",
       cadence_copy_drift}
    ]

    for {expected_path, invalid} <- invalid_cases do
      assert {:error, report} = Orbital.Artifact.Catalog.validate(invalid)
      assert Enum.any?(report["errors"], &(&1["path"] == expected_path))
    end
  end

  defp gate_review_index(repair) do
    Enum.find_index(
      get_in(repair, ["operator_review_package", "rows"]),
      &(Map.get(&1, "review_type") == "quality_gate_review" and
          Map.get(&1, "source") == @repair_quality_gate_source)
    )
  end

  defp gate_import_index(repair) do
    Enum.find_index(
      get_in(repair, ["scheduler_handoff_manifest", "rows"]),
      &(Map.get(&1, "source_review_type") == "quality_gate_review" and
          Map.get(&1, "source") == @repair_quality_gate_source)
    )
  end

  defp read_json!(path) do
    path
    |> File.read!()
    |> :json.decode()
  end
end
