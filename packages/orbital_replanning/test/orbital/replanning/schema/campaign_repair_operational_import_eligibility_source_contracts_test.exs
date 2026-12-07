defmodule Orbital.Replanning.Schema.CampaignRepairOperationalImportEligibilitySourceContractsTest do
  use ExUnit.Case, async: true

  setup do
    artifact = read_json!("study_results/leo_constellation_campaign_repair_v2.json")
    source_summary = read_json!("study_results/operational_import_eligibility_summary_v2.json")

    artifact =
      artifact
      |> Map.put("source_operational_import_eligibility_summary", source_summary)
      |> Map.drop(["operator_review_package", "scheduler_handoff_manifest"])

    %{artifact: artifact}
  end

  test "validates the optional V2 source operational import-eligibility summary", %{
    artifact: artifact
  } do
    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             Orbital.Artifact.Catalog.validate(artifact)

    assert {:ok, %{"schema_contract" => "operational_import_eligibility_summary.v2"}} =
             artifact
             |> Map.fetch!("source_operational_import_eligibility_summary")
             |> Orbital.Artifact.Catalog.validate()

    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             artifact
             |> Map.delete("source_operational_import_eligibility_summary")
             |> Orbital.Artifact.Catalog.validate()
  end

  test "rejects V2 source operational import-eligibility drift at the source path", %{
    artifact: artifact
  } do
    invalid_model =
      put_in(
        artifact,
        ["source_operational_import_eligibility_summary", "model"],
        "legacy_operational_import_eligibility_model"
      )

    assert {:error, model_report} = Orbital.Artifact.Catalog.validate(invalid_model)

    assert Enum.any?(
             model_report["errors"],
             &(&1["path"] == "$.source_operational_import_eligibility_summary.model")
           )

    invalid_shape = Map.put(artifact, "source_operational_import_eligibility_summary", [])

    assert {:error, shape_report} = Orbital.Artifact.Catalog.validate(invalid_shape)

    assert Enum.any?(
             shape_report["errors"],
             &(&1["path"] == "$.source_operational_import_eligibility_summary")
           )
  end

  test "exports the source operational import-eligibility property" do
    assert {:ok, schema} = Orbital.Artifact.JsonExport.json_schema("campaign_repair.v3")

    assert get_in(
             schema,
             ["properties", "source_operational_import_eligibility_summary", "type"]
           ) == "object"

    assert get_in(schema, ["$defs", "operational_import_eligibility_summary.v2", "type"]) ==
             "object"
  end

  defp read_json!(path) do
    path
    |> File.read!()
    |> :json.decode()
  end
end
