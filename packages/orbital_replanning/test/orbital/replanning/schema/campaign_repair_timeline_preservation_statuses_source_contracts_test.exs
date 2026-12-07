defmodule Orbital.Replanning.Schema.CampaignRepairTimelinePreservationStatusesSourceContractsTest do
  use ExUnit.Case, async: true

  @source_field "source_timeline_preservation_statuses"

  setup do
    artifact = read_json!("study_results/leo_constellation_campaign_repair_v2.json")
    source_status = read_json!("study_results/timeline_preservation_status_v1.json")

    artifact =
      artifact
      |> Map.drop(["operator_review_package", "scheduler_handoff_manifest"])
      |> Map.put(@source_field, [source_status])

    %{artifact: artifact}
  end

  test "validates every optional V2 source preservation status", %{artifact: artifact} do
    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             Orbital.Artifact.Catalog.validate(artifact)

    assert Enum.all?(artifact[@source_field], fn status ->
             match?(
               {:ok, %{"schema_contract" => "timeline_preservation_status.v1"}},
               Orbital.Artifact.Catalog.validate(status)
             )
           end)

    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             artifact
             |> Map.delete(@source_field)
             |> Orbital.Artifact.Catalog.validate()
  end

  test "rejects indexed source preservation-status drift at the distinct V2 path", %{
    artifact: artifact
  } do
    invalid_contract =
      put_in(artifact, [@source_field, Access.at(0), "schema_contract"], "wrong.v1")

    assert {:error, contract_report} = Orbital.Artifact.Catalog.validate(invalid_contract)

    assert Enum.any?(
             contract_report["errors"],
             &(&1["path"] == "$.#{@source_field}[0].schema_contract")
           )

    invalid_shape = Map.put(artifact, @source_field, %{})

    assert {:error, shape_report} = Orbital.Artifact.Catalog.validate(invalid_shape)
    assert Enum.any?(shape_report["errors"], &(&1["path"] == "$.#{@source_field}"))
  end

  test "exports the plural source preservation-status property" do
    assert {:ok, schema} = Orbital.Artifact.JsonExport.json_schema("campaign_repair.v3")
    assert get_in(schema, ["properties", @source_field, "type"]) == "array"

    assert get_in(schema, ["$defs", "timeline_preservation_status.v1", "type"]) == "object"
  end

  defp read_json!(path) do
    path
    |> File.read!()
    |> :json.decode()
  end
end
