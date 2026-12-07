defmodule Orbital.Replanning.Schema.CampaignRepairSchemaValidationSourceContractsTest do
  use ExUnit.Case, async: true

  setup do
    artifact = read_json!("study_results/leo_constellation_campaign_repair_v2.json")
    source_report = read_json!("study_results/schema_validation_report_v1.json")

    %{artifact: Map.put(artifact, "source_schema_validation_report", source_report)}
  end

  test "validates the optional V2 source schema-validation report", %{artifact: artifact} do
    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             Orbital.Artifact.Catalog.validate(artifact)

    assert {:ok, %{"schema_contract" => "schema_validation_report.v1"}} =
             artifact
             |> Map.fetch!("source_schema_validation_report")
             |> Orbital.Artifact.Catalog.validate()

    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             artifact
             |> Map.delete("source_schema_validation_report")
             |> Orbital.Artifact.Catalog.validate()
  end

  test "rejects V2 source schema-validation drift at the source path", %{artifact: artifact} do
    invalid_model =
      put_in(
        artifact,
        ["source_schema_validation_report", "model"],
        "legacy_schema_validator"
      )

    assert {:error, model_report} = Orbital.Artifact.Catalog.validate(invalid_model)

    assert Enum.any?(
             model_report["errors"],
             &(&1["path"] == "$.source_schema_validation_report.model")
           )

    invalid_shape = Map.put(artifact, "source_schema_validation_report", [])

    assert {:error, shape_report} = Orbital.Artifact.Catalog.validate(invalid_shape)

    assert Enum.any?(
             shape_report["errors"],
             &(&1["path"] == "$.source_schema_validation_report")
           )

    invalid_errors = put_in(artifact, ["source_schema_validation_report", "errors"], %{})

    assert {:error, errors_report} = Orbital.Artifact.Catalog.validate(invalid_errors)

    assert Enum.any?(
             errors_report["errors"],
             &(&1["path"] == "$.source_schema_validation_report.errors")
           )

    invalid_error =
      put_in(artifact, ["source_schema_validation_report", "errors"], ["invalid"])

    assert {:error, error_report} = Orbital.Artifact.Catalog.validate(invalid_error)

    assert Enum.any?(
             error_report["errors"],
             &(&1["path"] == "$.source_schema_validation_report.errors[0]")
           )
  end

  test "exports the source schema-validation property" do
    assert {:ok, schema} = Orbital.Artifact.JsonExport.json_schema("campaign_repair.v3")

    assert get_in(schema, ["properties", "source_schema_validation_report", "type"]) ==
             "object"

    assert get_in(schema, ["$defs", "schema_validation_report.v1", "type"]) == "object"
  end

  defp read_json!(path) do
    path
    |> File.read!()
    |> :json.decode()
  end
end
