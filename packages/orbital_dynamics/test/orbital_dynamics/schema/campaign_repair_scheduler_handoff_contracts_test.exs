defmodule OrbitalDynamics.Schema.CampaignRepairSchedulerHandoffContractsTest do
  use ExUnit.Case, async: true

  alias OrbitalDynamics.Schema
  alias Orbital.Replanning.Contracts.CampaignRepairSchedulerHandoffContracts

  setup do
    %{artifact: read_json!("study_results/campaign_repair_readiness_source_handoff_v2.json")}
  end

  test "validates checked V2 repair scheduler handoff manifests", %{artifact: artifact} do
    older_artifact = read_json!("study_results/leo_constellation_campaign_repair_v2.json")

    for checked <- [artifact, older_artifact] do
      assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
               Orbital.Artifact.Catalog.validate(checked)
    end
  end

  test "keeps the repair scheduler handoff manifest optional", %{artifact: artifact} do
    artifact = Map.delete(artifact, "scheduler_handoff_manifest")

    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             Orbital.Artifact.Catalog.validate(artifact)
  end

  test "rejects standalone manifest drift", %{artifact: artifact} do
    invalid_cases = [
      {"$.scheduler_handoff_manifest.row_count",
       update_in(artifact, ["scheduler_handoff_manifest", "row_count"], &(&1 + 1))},
      {"$.scheduler_handoff_manifest.rows[0].import_status",
       put_in(
         artifact,
         ["scheduler_handoff_manifest", "rows", Access.at(0), "import_status"],
         "legacy"
       )},
      {"$.scheduler_handoff_manifest.model_limits",
       put_in(artifact, ["scheduler_handoff_manifest", "model_limits"], ["writes_cadence"])}
    ]

    for {expected_path, invalid} <- invalid_cases do
      assert {:error, report} = Orbital.Artifact.Catalog.validate(invalid)
      assert Enum.any?(report["errors"], &(&1["path"] == expected_path))
    end
  end

  test "rejects repair source and operator-review join drift", %{artifact: artifact} do
    invalid_cases = [
      {"$.scheduler_handoff_manifest.source_artifact_type",
       put_in(
         artifact,
         ["scheduler_handoff_manifest", "source_artifact_type"],
         "campaign_plan.v2"
       )},
      {"$.scheduler_handoff_manifest.source_artifact_id",
       put_in(artifact, ["scheduler_handoff_manifest", "source_artifact_id"], "another_repair")},
      {"$.scheduler_handoff_manifest.assumptions.row_source",
       put_in(
         artifact,
         ["scheduler_handoff_manifest", "assumptions", "row_source"],
         "campaign_repair.activities"
       )},
      {"$.scheduler_handoff_manifest.provenance.source_review_count",
       update_in(
         artifact,
         ["scheduler_handoff_manifest", "provenance", "source_review_count"],
         &(&1 + 1)
       )},
      {"$.scheduler_handoff_manifest.rows[0].source_review_row_id",
       put_in(
         artifact,
         ["operator_review_package", "rows", Access.at(0), "id"],
         "another_review_row"
       )},
      {"$.operator_review_package", Map.delete(artifact, "operator_review_package")}
    ]

    for {expected_path, invalid} <- invalid_cases do
      assert {:error, report} = Orbital.Artifact.Catalog.validate(invalid)
      assert Enum.any?(report["errors"], &(&1["path"] == expected_path))
    end
  end

  test "joins manifest rows only to the scheduler-eligible operator reviews", %{
    artifact: artifact
  } do
    operator_only_row = %{
      "id" => "model_acceptance_review:operator_only",
      "review_type" => "model_acceptance_review"
    }

    artifact =
      artifact
      |> update_in(
        ["operator_review_package", "rows"],
        &[operator_only_row | &1]
      )
      |> update_in(["operator_review_package", "review_count"], &(&1 + 1))
      |> update_in(
        ["scheduler_handoff_manifest", "provenance", "source_review_count"],
        &(&1 + 1)
      )

    assert CampaignRepairSchedulerHandoffContracts.validate([], artifact) == []
  end

  test "exports the nested repair scheduler handoff contract" do
    assert {:ok, schema} = Schema.json_schema("campaign_repair.v3")

    assert get_in(schema, ["properties", "scheduler_handoff_manifest", "type"]) == "object"
    assert get_in(schema, ["$defs", "scheduler_handoff_manifest.v2", "type"]) == "object"

    assert get_in(schema, [
             "$defs",
             "scheduler_handoff_manifest.v2",
             "properties",
             "model",
             "const"
           ]) == "artifact_only_scheduler_handoff_manifest"
  end

  defp read_json!(path) do
    path
    |> File.read!()
    |> :json.decode()
  end
end
