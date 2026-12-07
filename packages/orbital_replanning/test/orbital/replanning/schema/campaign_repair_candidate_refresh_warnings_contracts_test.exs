defmodule Orbital.Replanning.Schema.CampaignRepairCandidateRefreshWarningsContractsTest do
  use ExUnit.Case, async: true

  @source_field "source_candidate_refresh_warnings"

  setup do
    artifact = read_json!("study_results/leo_constellation_campaign_repair_v2.json")

    %{artifact: Map.put(artifact, @source_field, ["source warning", "source warning"])}
  end

  test "validates exact source warning lists and keeps the field optional", %{artifact: artifact} do
    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             Orbital.Artifact.Catalog.validate(artifact)

    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             artifact
             |> Map.put(@source_field, [])
             |> Orbital.Artifact.Catalog.validate()

    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             artifact
             |> Map.delete(@source_field)
             |> Orbital.Artifact.Catalog.validate()
  end

  test "rejects a non-list source warnings field", %{artifact: artifact} do
    assert {:error, report} =
             artifact
             |> Map.put(@source_field, %{})
             |> Orbital.Artifact.Catalog.validate()

    assert Enum.any?(
             report["errors"],
             &(&1["path"] == "$.#{@source_field}" and
                 String.contains?(&1["message"], "list"))
           )
  end

  test "rejects non-string warning items at the exact source index", %{artifact: artifact} do
    assert {:error, report} =
             artifact
             |> Map.put(@source_field, ["valid", 42])
             |> Orbital.Artifact.Catalog.validate()

    assert Enum.any?(
             report["errors"],
             &(&1["path"] == "$.#{@source_field}[1]" and
                 String.contains?(&1["message"], "string"))
           )
  end

  test "exports the optional source warnings property as a string array" do
    assert {:ok, schema} = Orbital.Artifact.JsonExport.json_schema("campaign_repair.v3")
    assert get_in(schema, ["properties", @source_field, "type"]) == "array"
    assert get_in(schema, ["properties", @source_field, "items", "type"]) == "string"
  end

  defp read_json!(path) do
    path
    |> File.read!()
    |> :json.decode()
  end
end
