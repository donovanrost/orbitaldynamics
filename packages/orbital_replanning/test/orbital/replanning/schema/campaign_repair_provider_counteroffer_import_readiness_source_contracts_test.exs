defmodule Orbital.Replanning.Schema.CampaignRepairProviderCounterofferImportReadinessSourceContractsTest do
  use ExUnit.Case, async: true

  setup do
    artifact = read_json!("study_results/leo_constellation_campaign_repair_v2.json")

    source_summary =
      read_json!("study_results/provider_counteroffer_import_readiness_summary_v1.json")

    artifact =
      artifact
      |> Map.drop(["operator_review_package", "scheduler_handoff_manifest"])
      |> Map.put("source_provider_counteroffer_import_readiness_summary", source_summary)

    %{artifact: artifact}
  end

  test "validates the optional V2 source provider-counteroffer import-readiness summary", %{
    artifact: artifact
  } do
    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             Orbital.Artifact.Catalog.validate(artifact)

    assert {:ok, %{"schema_contract" => "provider_counteroffer_import_readiness_summary.v1"}} =
             artifact
             |> Map.fetch!("source_provider_counteroffer_import_readiness_summary")
             |> Orbital.Artifact.Catalog.validate()

    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             artifact
             |> Map.delete("source_provider_counteroffer_import_readiness_summary")
             |> Orbital.Artifact.Catalog.validate()
  end

  test "rejects V2 source provider-counteroffer import-readiness drift at the source path", %{
    artifact: artifact
  } do
    invalid_model =
      put_in(
        artifact,
        ["source_provider_counteroffer_import_readiness_summary", "model"],
        "legacy_provider_counteroffer_import_readiness_model"
      )

    assert {:error, model_report} = Orbital.Artifact.Catalog.validate(invalid_model)

    assert Enum.any?(
             model_report["errors"],
             &(&1["path"] ==
                 "$.source_provider_counteroffer_import_readiness_summary.model")
           )

    invalid_shape =
      Map.put(artifact, "source_provider_counteroffer_import_readiness_summary", [])

    assert {:error, shape_report} = Orbital.Artifact.Catalog.validate(invalid_shape)

    assert Enum.any?(
             shape_report["errors"],
             &(&1["path"] ==
                 "$.source_provider_counteroffer_import_readiness_summary")
           )
  end

  test "exports the source provider-counteroffer import-readiness property" do
    assert {:ok, schema} = Orbital.Artifact.JsonExport.json_schema("campaign_repair.v3")

    assert get_in(
             schema,
             [
               "properties",
               "source_provider_counteroffer_import_readiness_summary",
               "type"
             ]
           ) == "object"

    assert get_in(
             schema,
             ["$defs", "provider_counteroffer_import_readiness_summary.v1", "type"]
           ) == "object"
  end

  defp read_json!(path) do
    path
    |> File.read!()
    |> :json.decode()
  end
end
