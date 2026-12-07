defmodule Orbital.Replanning.Schema.CampaignRepairCandidateRefreshModelLimitsContractsTest do
  use ExUnit.Case, async: true

  @source_field "source_candidate_refresh_model_limits"

  setup do
    artifact = read_json!("study_results/leo_constellation_campaign_repair_v2.json")

    %{
      artifact: Map.put(artifact, @source_field, Orbital.Campaign.CandidateRefresh.model_limits())
    }
  end

  test "validates the exact source limits and keeps the field optional", %{artifact: artifact} do
    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             Orbital.Artifact.Catalog.validate(artifact)

    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             artifact
             |> Map.delete(@source_field)
             |> Orbital.Artifact.Catalog.validate()
  end

  test "rejects a non-list source limit field", %{artifact: artifact} do
    assert {:error, report} =
             artifact
             |> Map.put(@source_field, %{})
             |> Orbital.Artifact.Catalog.validate()

    assert Enum.any?(report["errors"], fn error ->
             error["path"] == "$.#{@source_field}" and
               String.contains?(error["message"], "list")
           end)
  end

  test "rejects stale or reordered source limits at the exact path", %{artifact: artifact} do
    invalid_limits = [
      ["stale_candidate_refresh_limit"],
      Enum.reverse(Orbital.Campaign.CandidateRefresh.model_limits())
    ]

    Enum.each(invalid_limits, fn model_limits ->
      assert {:error, report} =
               artifact
               |> Map.put(@source_field, model_limits)
               |> Orbital.Artifact.Catalog.validate()

      assert Enum.any?(
               report["errors"],
               &(&1["path"] == "$.#{@source_field}" and
                   &1["message"] == "must match candidate refresh model limits")
             )
    end)
  end

  test "exports the same exact list schema as CandidateRefresh" do
    assert {:ok, repair_schema} = Orbital.Artifact.JsonExport.json_schema("campaign_repair.v3")
    assert {:ok, refresh_schema} = Orbital.Artifact.JsonExport.json_schema("candidate_refresh.v2")

    assert get_in(repair_schema, ["properties", @source_field]) ==
             get_in(refresh_schema, ["properties", "model_limits"])
  end

  defp read_json!(path) do
    path
    |> File.read!()
    |> :json.decode()
  end
end
