defmodule Orbital.Replanning.Schema.CampaignRepairValidationSafetyCaseSourceContractsTest do
  use ExUnit.Case, async: true

  setup do
    artifact = read_json!("study_results/leo_constellation_campaign_repair_v2.json")
    source_summary = read_json!("study_results/validation_safety_case_summary_v2.json")

    artifact =
      artifact
      |> Map.drop(["operator_review_package", "scheduler_handoff_manifest"])
      |> Map.put("source_validation_safety_case_summary", source_summary)

    %{artifact: artifact}
  end

  test "validates the optional V2 source validation-safety-case summary", %{artifact: artifact} do
    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             Orbital.Artifact.Catalog.validate(artifact)

    assert {:ok, %{"schema_contract" => "validation_safety_case_summary.v2"}} =
             artifact
             |> Map.fetch!("source_validation_safety_case_summary")
             |> Orbital.Artifact.Catalog.validate()

    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             artifact
             |> Map.delete("source_validation_safety_case_summary")
             |> Orbital.Artifact.Catalog.validate()
  end

  test "rejects V2 source validation-safety-case drift at the source path", %{
    artifact: artifact
  } do
    invalid_model =
      put_in(
        artifact,
        ["source_validation_safety_case_summary", "model"],
        "legacy_validation_safety_case_summary"
      )

    assert {:error, model_report} = Orbital.Artifact.Catalog.validate(invalid_model)

    assert Enum.any?(
             model_report["errors"],
             &(&1["path"] == "$.source_validation_safety_case_summary.model")
           )

    invalid_shape = Map.put(artifact, "source_validation_safety_case_summary", [])

    assert {:error, shape_report} = Orbital.Artifact.Catalog.validate(invalid_shape)

    assert Enum.any?(
             shape_report["errors"],
             &(&1["path"] == "$.source_validation_safety_case_summary")
           )

    invalid_evidence =
      put_in(artifact, ["source_validation_safety_case_summary", "evidence"], %{})

    assert {:error, evidence_report} = Orbital.Artifact.Catalog.validate(invalid_evidence)

    assert Enum.any?(
             evidence_report["errors"],
             &(&1["path"] == "$.source_validation_safety_case_summary.evidence")
           )

    invalid_evidence_row =
      put_in(artifact, ["source_validation_safety_case_summary", "evidence"], ["invalid"])

    assert {:error, evidence_row_report} = Orbital.Artifact.Catalog.validate(invalid_evidence_row)

    assert Enum.any?(
             evidence_row_report["errors"],
             &(&1["path"] == "$.source_validation_safety_case_summary.evidence[0]")
           )
  end

  test "exports the source validation-safety-case property" do
    assert {:ok, schema} = Orbital.Artifact.JsonExport.json_schema("campaign_repair.v3")

    assert get_in(schema, [
             "properties",
             "source_validation_safety_case_summary",
             "type"
           ]) == "object"

    assert get_in(schema, ["$defs", "validation_safety_case_summary.v2", "type"]) ==
             "object"
  end

  defp read_json!(path) do
    path
    |> File.read!()
    |> :json.decode()
  end
end
