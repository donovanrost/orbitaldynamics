defmodule Orbital.Replanning.Schema.CampaignRepairContactAllocationProviderReservationRequestSummariesSourceContractsTest do
  use ExUnit.Case, async: true

  @singular_field "source_contact_allocation_provider_reservation_request_summary"
  @plural_field "source_contact_allocation_provider_reservation_request_summaries"

  setup do
    artifact =
      "study_results/leo_constellation_campaign_repair_v2.json"
      |> read_json!()
      |> Map.drop(["operator_review_package", "scheduler_handoff_manifest"])

    source_summary =
      read_json!("study_results/contact_allocation_provider_reservation_request_summary_v2.json")

    artifact =
      artifact
      |> Map.put(@singular_field, source_summary)
      |> Map.put(@plural_field, [source_summary, source_summary])

    %{artifact: artifact}
  end

  test "validates every ordered V2 source provider-reservation-request summary", %{
    artifact: artifact
  } do
    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             Orbital.Artifact.Catalog.validate(artifact)

    assert Enum.all?(artifact[@plural_field], fn summary ->
             match?(
               {:ok,
                %{
                  "schema_contract" =>
                    "contact_allocation_provider_reservation_request_summary.v2"
                }},
               Orbital.Artifact.Catalog.validate(summary)
             )
           end)

    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             artifact
             |> Map.delete(@singular_field)
             |> Orbital.Artifact.Catalog.validate()

    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             artifact
             |> Map.delete(@plural_field)
             |> Orbital.Artifact.Catalog.validate()
  end

  test "rejects indexed source drift and a non-list plural shape", %{artifact: artifact} do
    invalid_count =
      put_in(
        artifact,
        [@plural_field, Access.at(1), "provider_reservation_request_contact_count"],
        99
      )

    assert {:error, count_report} = Orbital.Artifact.Catalog.validate(invalid_count)

    assert Enum.any?(
             count_report["errors"],
             &(&1["path"] ==
                 "$.#{@plural_field}[1].provider_reservation_request_contact_count")
           )

    invalid_shape = Map.put(artifact, @plural_field, %{})

    assert {:error, shape_report} = Orbital.Artifact.Catalog.validate(invalid_shape)
    assert Enum.any?(shape_report["errors"], &(&1["path"] == "$.#{@plural_field}"))
  end

  test "rejects drift and absence in the singular compatibility mirror", %{
    artifact: artifact
  } do
    drifted =
      update_in(artifact, [@singular_field], &Map.put(&1, "compatibility_marker", "drift"))

    assert {:error, drift_report} = Orbital.Artifact.Catalog.validate(drifted)

    assert Enum.any?(
             drift_report["errors"],
             &(&1["path"] == "$.#{@singular_field}" and
                 String.contains?(&1["message"], "#{@plural_field}[0]"))
           )

    assert {:error, empty_report} =
             artifact
             |> Map.put(@plural_field, [])
             |> Orbital.Artifact.Catalog.validate()

    assert Enum.any?(
             empty_report["errors"],
             &(&1["path"] == "$.#{@singular_field}" and
                 String.contains?(&1["message"], "#{@plural_field}[0]"))
           )
  end

  test "exports the plural source provider-reservation-request property" do
    assert {:ok, schema} = Orbital.Artifact.JsonExport.json_schema("campaign_repair.v3")
    assert get_in(schema, ["properties", @plural_field, "type"]) == "array"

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
