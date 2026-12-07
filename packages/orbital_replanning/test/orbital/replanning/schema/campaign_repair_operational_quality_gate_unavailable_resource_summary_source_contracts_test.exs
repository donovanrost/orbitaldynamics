defmodule Orbital.Replanning.Schema.CampaignRepairOperationalQualityGateUnavailableResourceSummarySourceContractsTest do
  use ExUnit.Case, async: true

  setup do
    artifact = read_json!("study_results/leo_constellation_campaign_repair_v2.json")

    source_summary =
      read_json!("study_results/operational_quality_gate_unavailable_resource_summary_v2.json")

    artifact =
      artifact
      |> Map.put("source_operational_quality_gate_unavailable_resource_summary", source_summary)
      |> Map.drop(["operator_review_package", "scheduler_handoff_manifest"])

    %{artifact: artifact}
  end

  test "validates the optional V2 source unavailable-resource quality-gate summary", %{
    artifact: artifact
  } do
    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             Orbital.Artifact.Catalog.validate(artifact)

    assert {:ok,
            %{
              "schema_contract" => "operational_quality_gate_unavailable_resource_summary.v2"
            }} =
             artifact
             |> Map.fetch!("source_operational_quality_gate_unavailable_resource_summary")
             |> Orbital.Artifact.Catalog.validate()

    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             artifact
             |> Map.delete("source_operational_quality_gate_unavailable_resource_summary")
             |> Orbital.Artifact.Catalog.validate()
  end

  test "rejects V2 source unavailable-resource drift at the source path", %{
    artifact: artifact
  } do
    invalid_count =
      put_in(
        artifact,
        [
          "source_operational_quality_gate_unavailable_resource_summary",
          "unavailable_resource_pressure_count"
        ],
        99
      )

    assert {:error, count_report} = Orbital.Artifact.Catalog.validate(invalid_count)

    assert Enum.any?(
             count_report["errors"],
             &(&1["path"] ==
                 "$.source_operational_quality_gate_unavailable_resource_summary.unavailable_resource_pressure_count")
           )

    invalid_shape =
      Map.put(artifact, "source_operational_quality_gate_unavailable_resource_summary", [])

    assert {:error, shape_report} = Orbital.Artifact.Catalog.validate(invalid_shape)

    assert Enum.any?(
             shape_report["errors"],
             &(&1["path"] ==
                 "$.source_operational_quality_gate_unavailable_resource_summary")
           )
  end

  test "exports the source unavailable-resource quality-gate property" do
    assert {:ok, schema} = Orbital.Artifact.JsonExport.json_schema("campaign_repair.v3")

    assert get_in(
             schema,
             [
               "properties",
               "source_operational_quality_gate_unavailable_resource_summary",
               "type"
             ]
           ) == "object"

    assert get_in(
             schema,
             ["$defs", "operational_quality_gate_unavailable_resource_summary.v2", "type"]
           ) == "object"
  end

  defp read_json!(path) do
    path
    |> File.read!()
    |> :json.decode()
  end
end
