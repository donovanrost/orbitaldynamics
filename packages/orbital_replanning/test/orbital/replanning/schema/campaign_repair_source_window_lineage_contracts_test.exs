defmodule Orbital.Replanning.Schema.CampaignRepairSourceWindowLineageContractsTest do
  use ExUnit.Case, async: true

  @source_field "source_window_lineage"

  setup do
    artifact = read_json!("study_results/leo_constellation_campaign_repair_v2.json")
    lineage = read_json!("study_results/source_window_lineage_v1.json")

    %{artifact: Map.put(artifact, @source_field, [lineage])}
  end

  test "validates every optional V2 source-window lineage row", %{artifact: artifact} do
    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             Orbital.Artifact.Catalog.validate(artifact)

    assert Enum.all?(artifact[@source_field], fn lineage ->
             match?(
               {:ok, %{"schema_contract" => "source_window_lineage.v1"}},
               Orbital.Artifact.Catalog.validate(lineage)
             )
           end)

    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             artifact
             |> Map.delete(@source_field)
             |> Orbital.Artifact.Catalog.validate()
  end

  test "rejects indexed lineage drift at the V2 source path", %{artifact: artifact} do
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

  test "exports the source-window lineage property and nested contract" do
    assert {:ok, schema} = Orbital.Artifact.JsonExport.json_schema("campaign_repair.v3")
    assert get_in(schema, ["properties", @source_field, "type"]) == "array"

    assert get_in(schema, ["$defs", "source_window_lineage.v1", "type"]) == "object"
  end

  defp read_json!(path) do
    path
    |> File.read!()
    |> :json.decode()
  end
end
