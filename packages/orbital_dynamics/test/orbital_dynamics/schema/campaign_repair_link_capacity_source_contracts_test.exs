defmodule OrbitalDynamics.Schema.CampaignRepairLinkCapacitySourceContractsTest do
  use ExUnit.Case, async: true

  alias OrbitalDynamics.Schema

  setup do
    artifact = read_json!("study_results/leo_constellation_campaign_repair_v2.json")
    source_report = read_json!("study_results/link_capacity_report_v1.json")

    artifact =
      artifact
      |> Map.drop(["operator_review_package", "scheduler_handoff_manifest"])
      |> Map.put("source_link_capacity_report", source_report)

    %{artifact: artifact}
  end

  test "validates the optional V2 source link-capacity report", %{artifact: artifact} do
    assert {:ok, %{"schema_contract" => "campaign_repair.v2"}} =
             Schema.validate_artifact(artifact)

    assert {:ok, %{"schema_contract" => "link_capacity_report.v1"}} =
             artifact
             |> Map.fetch!("source_link_capacity_report")
             |> Schema.validate_artifact()

    assert {:ok, %{"schema_contract" => "campaign_repair.v2"}} =
             artifact
             |> Map.delete("source_link_capacity_report")
             |> Schema.validate_artifact()
  end

  test "rejects V2 source link-capacity drift at the source path", %{artifact: artifact} do
    invalid_model =
      put_in(
        artifact,
        ["source_link_capacity_report", "model"],
        "legacy_link_capacity"
      )

    assert {:error, model_report} = Schema.validate_artifact(invalid_model)

    assert Enum.any?(
             model_report["errors"],
             &(&1["path"] == "$.source_link_capacity_report.model")
           )

    invalid_shape = Map.put(artifact, "source_link_capacity_report", [])

    assert {:error, shape_report} = Schema.validate_artifact(invalid_shape)

    assert Enum.any?(
             shape_report["errors"],
             &(&1["path"] == "$.source_link_capacity_report")
           )
  end

  test "exports the source link-capacity property" do
    assert {:ok, schema} = Schema.json_schema("campaign_repair.v2")

    assert get_in(schema, [
             "properties",
             "source_link_capacity_report",
             "type"
           ]) == "object"

    assert get_in(schema, ["$defs", "link_capacity_report.v1", "type"]) == "object"
  end

  defp read_json!(path) do
    path
    |> File.read!()
    |> :json.decode()
  end
end
