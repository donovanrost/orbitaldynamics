defmodule Orbital.Replanning.Schema.CampaignRepairTimelineActivityLifecycleStatesSourceContractsTest do
  use ExUnit.Case, async: true

  @source_field "source_timeline_activity_lifecycle_states"

  setup do
    artifact = read_json!("study_results/leo_constellation_campaign_repair_v2.json")
    source_state = read_json!("study_results/timeline_activity_lifecycle_state_v2.json")

    artifact =
      artifact
      |> Map.drop(["operator_review_package", "scheduler_handoff_manifest"])
      |> Map.put(@source_field, [source_state])

    %{artifact: artifact}
  end

  test "validates every optional V2 source activity-lifecycle state", %{artifact: artifact} do
    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             Orbital.Artifact.Catalog.validate(artifact)

    assert Enum.all?(artifact[@source_field], fn state ->
             match?(
               {:ok, %{"schema_contract" => "timeline_activity_lifecycle_state.v2"}},
               Orbital.Artifact.Catalog.validate(state)
             )
           end)

    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             artifact
             |> Map.delete(@source_field)
             |> Orbital.Artifact.Catalog.validate()
  end

  test "rejects indexed source activity-lifecycle drift at the distinct V2 path", %{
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

  test "exports the plural source activity-lifecycle property" do
    assert {:ok, schema} = Orbital.Artifact.JsonExport.json_schema("campaign_repair.v3")
    assert get_in(schema, ["properties", @source_field, "type"]) == "array"

    assert get_in(schema, ["$defs", "timeline_activity_lifecycle_state.v2", "type"]) ==
             "object"
  end

  defp read_json!(path) do
    path
    |> File.read!()
    |> :json.decode()
  end
end
