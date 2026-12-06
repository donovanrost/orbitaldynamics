defmodule OrbitalDynamics.Schema.CampaignRepairStationReservationSourceContractsTest do
  use ExUnit.Case, async: true

  alias OrbitalDynamics.Schema

  setup do
    artifact =
      "study_results/leo_constellation_campaign_repair_v2.json"
      |> read_json!()
      |> Map.drop(["operator_review_package", "scheduler_handoff_manifest"])

    source_report =
      "study_results/station_calendar_report_v2.json"
      |> read_json!()
      |> Orbital.Contacts.GroundNetwork.StationCalendar.reservation_report()

    %{artifact: Map.put(artifact, "source_station_reservation_report", source_report)}
  end

  test "validates the optional V2 source station-reservation report", %{artifact: artifact} do
    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             Orbital.Artifact.Catalog.validate(artifact)

    assert {:ok, %{"schema_contract" => "station_reservation_report.v2"}} =
             artifact
             |> Map.fetch!("source_station_reservation_report")
             |> Orbital.Artifact.Catalog.validate()

    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             artifact
             |> Map.delete("source_station_reservation_report")
             |> Orbital.Artifact.Catalog.validate()
  end

  test "rejects V2 source station-reservation drift at the source path", %{
    artifact: artifact
  } do
    invalid_model =
      put_in(
        artifact,
        ["source_station_reservation_report", "model"],
        "legacy_station_reservation"
      )

    assert {:error, model_report} = Orbital.Artifact.Catalog.validate(invalid_model)

    assert Enum.any?(
             model_report["errors"],
             &(&1["path"] == "$.source_station_reservation_report.model")
           )

    invalid_shape = Map.put(artifact, "source_station_reservation_report", [])

    assert {:error, shape_report} = Orbital.Artifact.Catalog.validate(invalid_shape)

    assert Enum.any?(
             shape_report["errors"],
             &(&1["path"] == "$.source_station_reservation_report")
           )
  end

  test "exports the nested source station-reservation contract" do
    assert {:ok, schema} = Schema.json_schema("campaign_repair.v3")

    assert get_in(schema, [
             "properties",
             "source_station_reservation_report",
             "type"
           ]) == "object"

    assert get_in(schema, ["$defs", "station_reservation_report.v2", "type"]) == "object"
  end

  defp read_json!(path) do
    path
    |> File.read!()
    |> :json.decode()
  end
end
