defmodule Orbital.Replanning.Schema.CampaignRepairOperationalExecutionBoundarySummarySourceContractsTest do
  use ExUnit.Case, async: true

  setup do
    artifact = read_json!("study_results/leo_constellation_campaign_repair_v2.json")
    source_summary = read_json!("study_results/operational_execution_boundary_summary_v2.json")

    artifact =
      artifact
      |> Map.put("source_operational_execution_boundary_summary", source_summary)
      |> Map.drop(["operator_review_package", "scheduler_handoff_manifest"])

    %{artifact: artifact}
  end

  test "validates the optional V2 source operational execution-boundary summary", %{
    artifact: artifact
  } do
    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             Orbital.Artifact.Catalog.validate(artifact)

    assert {:ok, %{"schema_contract" => "operational_execution_boundary_summary.v2"}} =
             artifact
             |> Map.fetch!("source_operational_execution_boundary_summary")
             |> Orbital.Artifact.Catalog.validate()

    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             artifact
             |> Map.delete("source_operational_execution_boundary_summary")
             |> Orbital.Artifact.Catalog.validate()
  end

  test "rejects V2 source operational execution-boundary drift at the source path", %{
    artifact: artifact
  } do
    invalid_authority =
      put_in(
        artifact,
        ["source_operational_execution_boundary_summary", "operator_authority_granted"],
        true
      )

    assert {:error, authority_report} = Orbital.Artifact.Catalog.validate(invalid_authority)

    assert Enum.any?(
             authority_report["errors"],
             &(&1["path"] ==
                 "$.source_operational_execution_boundary_summary.operator_authority_granted")
           )

    invalid_shape = Map.put(artifact, "source_operational_execution_boundary_summary", [])

    assert {:error, shape_report} = Orbital.Artifact.Catalog.validate(invalid_shape)

    assert Enum.any?(
             shape_report["errors"],
             &(&1["path"] == "$.source_operational_execution_boundary_summary")
           )
  end

  test "exports the source operational execution-boundary property" do
    assert {:ok, schema} = Orbital.Artifact.JsonExport.json_schema("campaign_repair.v3")

    assert get_in(
             schema,
             ["properties", "source_operational_execution_boundary_summary", "type"]
           ) == "object"

    assert get_in(schema, ["$defs", "operational_execution_boundary_summary.v2", "type"]) ==
             "object"
  end

  defp read_json!(path) do
    path
    |> File.read!()
    |> :json.decode()
  end
end
