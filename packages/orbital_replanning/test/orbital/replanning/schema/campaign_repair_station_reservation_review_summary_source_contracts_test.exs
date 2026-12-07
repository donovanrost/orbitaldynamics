defmodule Orbital.Replanning.Schema.CampaignRepairStationReservationReviewSummarySourceContractsTest do
  use ExUnit.Case, async: true

  setup do
    artifact =
      "study_results/leo_constellation_campaign_repair_v2.json"
      |> read_json!()
      |> Map.drop(["operator_review_package", "scheduler_handoff_manifest"])

    source_summary = read_json!("study_results/station_reservation_review_summary_v2.json")

    %{
      artifact: Map.put(artifact, "source_station_reservation_review_summary", source_summary)
    }
  end

  test "validates the optional V2 source station reservation review summary", %{
    artifact: artifact
  } do
    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             Orbital.Artifact.Catalog.validate(artifact)

    assert {:ok, %{"schema_contract" => "station_reservation_review_summary.v2"}} =
             artifact
             |> Map.fetch!("source_station_reservation_review_summary")
             |> Orbital.Artifact.Catalog.validate()

    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             artifact
             |> Map.delete("source_station_reservation_review_summary")
             |> Orbital.Artifact.Catalog.validate()
  end

  test "rejects V2 source station reservation review drift at the source path", %{
    artifact: artifact
  } do
    invalid_count =
      put_in(
        artifact,
        ["source_station_reservation_review_summary", "reservation_count"],
        99
      )

    assert {:error, count_report} = Orbital.Artifact.Catalog.validate(invalid_count)

    assert Enum.any?(
             count_report["errors"],
             &(&1["path"] ==
                 "$.source_station_reservation_review_summary.reservation_count")
           )

    invalid_shape = Map.put(artifact, "source_station_reservation_review_summary", [])

    assert {:error, shape_report} = Orbital.Artifact.Catalog.validate(invalid_shape)

    assert Enum.any?(
             shape_report["errors"],
             &(&1["path"] == "$.source_station_reservation_review_summary")
           )
  end

  test "exports the source station reservation review property" do
    assert {:ok, schema} = Orbital.Artifact.JsonExport.json_schema("campaign_repair.v3")

    assert get_in(
             schema,
             ["properties", "source_station_reservation_review_summary", "type"]
           ) == "object"

    assert get_in(schema, ["$defs", "station_reservation_review_summary.v2", "type"]) ==
             "object"
  end

  defp read_json!(path) do
    path
    |> File.read!()
    |> :json.decode()
  end
end
