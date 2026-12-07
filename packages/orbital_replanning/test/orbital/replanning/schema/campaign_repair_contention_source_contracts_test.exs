defmodule Orbital.Replanning.Schema.CampaignRepairContentionSourceContractsTest do
  use ExUnit.Case, async: true

  setup do
    artifact =
      "study_results/leo_constellation_campaign_repair_v2.json"
      |> read_json!()
      |> Map.drop(["operator_review_package", "scheduler_handoff_manifest"])

    resolution_report =
      get_in(artifact, [
        "source_contact_allocation_report",
        "contact_contention_resolution_report"
      ])

    %{
      artifact:
        Map.put(
          artifact,
          "source_contact_contention_resolution_report",
          resolution_report
        )
    }
  end

  test "validates the optional V2 contention-resolution source report", %{artifact: artifact} do
    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             Orbital.Artifact.Catalog.validate(artifact)

    assert {:ok, %{"schema_contract" => "contact_contention_resolution_report.v2"}} =
             artifact
             |> Map.fetch!("source_contact_contention_resolution_report")
             |> Orbital.Artifact.Catalog.validate()

    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             artifact
             |> Map.delete("source_contact_contention_resolution_report")
             |> Orbital.Artifact.Catalog.validate()
  end

  test "rejects V2 contention-resolution source drift at the source path", %{
    artifact: artifact
  } do
    invalid_model =
      put_in(
        artifact,
        ["source_contact_contention_resolution_report", "model"],
        "legacy_contention_resolution"
      )

    assert {:error, model_report} = Orbital.Artifact.Catalog.validate(invalid_model)

    assert Enum.any?(
             model_report["errors"],
             &(&1["path"] == "$.source_contact_contention_resolution_report.model")
           )

    invalid_shape = Map.put(artifact, "source_contact_contention_resolution_report", [])

    assert {:error, shape_report} = Orbital.Artifact.Catalog.validate(invalid_shape)

    assert Enum.any?(
             shape_report["errors"],
             &(&1["path"] == "$.source_contact_contention_resolution_report")
           )
  end

  test "exports the nested contention-resolution source contract" do
    assert {:ok, schema} = Orbital.Artifact.JsonExport.json_schema("campaign_repair.v3")

    assert get_in(schema, [
             "properties",
             "source_contact_contention_resolution_report",
             "type"
           ]) == "object"

    assert get_in(schema, [
             "$defs",
             "contact_contention_resolution_report.v2",
             "type"
           ]) == "object"
  end

  defp read_json!(path) do
    path
    |> File.read!()
    |> :json.decode()
  end
end
