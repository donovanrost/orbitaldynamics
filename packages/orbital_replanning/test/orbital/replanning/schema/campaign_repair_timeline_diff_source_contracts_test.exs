defmodule Orbital.Replanning.Schema.CampaignRepairTimelineDiffSourceContractsTest do
  use ExUnit.Case, async: true

  setup do
    artifact =
      "study_results/leo_constellation_campaign_repair_v2.json"
      |> read_json!()
      |> Map.drop(["operator_review_package", "scheduler_handoff_manifest"])

    source_report = read_json!("study_results/timeline_diff_report_v2.json")

    %{artifact: Map.put(artifact, "source_timeline_diff_report", source_report)}
  end

  test "validates the optional V2 source timeline-diff report", %{artifact: artifact} do
    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             Orbital.Artifact.Catalog.validate(artifact)

    assert {:ok, %{"schema_contract" => "timeline_diff_report.v2"}} =
             artifact
             |> Map.fetch!("source_timeline_diff_report")
             |> Orbital.Artifact.Catalog.validate()

    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             artifact
             |> Map.delete("source_timeline_diff_report")
             |> Orbital.Artifact.Catalog.validate()
  end

  test "rejects V2 source timeline-diff drift at the source path", %{artifact: artifact} do
    invalid_model =
      put_in(
        artifact,
        ["source_timeline_diff_report", "model"],
        "legacy_timeline_diff_model"
      )

    assert {:error, model_report} = Orbital.Artifact.Catalog.validate(invalid_model)

    assert Enum.any?(
             model_report["errors"],
             &(&1["path"] == "$.source_timeline_diff_report.model")
           )

    invalid_shape = Map.put(artifact, "source_timeline_diff_report", [])

    assert {:error, shape_report} = Orbital.Artifact.Catalog.validate(invalid_shape)

    assert Enum.any?(
             shape_report["errors"],
             &(&1["path"] == "$.source_timeline_diff_report")
           )
  end

  test "exports the source timeline-diff property" do
    assert {:ok, schema} = Orbital.Artifact.JsonExport.json_schema("campaign_repair.v3")

    assert get_in(schema, ["properties", "source_timeline_diff_report", "type"]) == "object"
    assert get_in(schema, ["$defs", "timeline_diff_report.v2", "type"]) == "object"
  end

  defp read_json!(path) do
    path
    |> File.read!()
    |> :json.decode()
  end
end
