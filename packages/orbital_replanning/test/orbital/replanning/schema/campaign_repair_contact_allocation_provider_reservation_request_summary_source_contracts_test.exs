defmodule Orbital.Replanning.Schema.CampaignRepairContactAllocationProviderReservationRequestSummarySourceContractsTest do
  use ExUnit.Case, async: true

  @source_field "source_contact_allocation_provider_reservation_request_summary"

  setup do
    artifact =
      "study_results/leo_constellation_campaign_repair_v2.json"
      |> read_json!()
      |> Map.drop(["operator_review_package", "scheduler_handoff_manifest"])

    source_summary =
      read_json!("study_results/contact_allocation_provider_reservation_request_summary_v2.json")

    %{artifact: Map.put(artifact, @source_field, source_summary)}
  end

  test "validates the optional V2 source provider-reservation request summary", %{
    artifact: artifact
  } do
    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             Orbital.Artifact.Catalog.validate(artifact)

    assert {:ok,
            %{
              "schema_contract" => "contact_allocation_provider_reservation_request_summary.v2"
            }} =
             artifact
             |> Map.fetch!(@source_field)
             |> Orbital.Artifact.Catalog.validate()

    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             artifact
             |> Map.delete(@source_field)
             |> Orbital.Artifact.Catalog.validate()
  end

  test "rejects source summary drift at the distinct V2 path", %{artifact: artifact} do
    invalid_count = put_in(artifact, [@source_field, "input_contact_count"], 99)

    assert {:error, count_report} = Orbital.Artifact.Catalog.validate(invalid_count)

    assert Enum.any?(
             count_report["errors"],
             &(&1["path"] == "$.#{@source_field}.input_contact_count")
           )

    invalid_shape = Map.put(artifact, @source_field, [])

    assert {:error, shape_report} = Orbital.Artifact.Catalog.validate(invalid_shape)

    assert Enum.any?(
             shape_report["errors"],
             &(&1["path"] == "$.#{@source_field}")
           )
  end

  test "exports the source provider-reservation request-summary property" do
    assert {:ok, schema} = Orbital.Artifact.JsonExport.json_schema("campaign_repair.v3")

    assert get_in(schema, ["properties", @source_field, "type"]) == "object"

    assert get_in(
             schema,
             [
               "$defs",
               "contact_allocation_provider_reservation_request_summary.v2",
               "type"
             ]
           ) == "object"
  end

  defp read_json!(path) do
    path
    |> File.read!()
    |> :json.decode()
  end
end
