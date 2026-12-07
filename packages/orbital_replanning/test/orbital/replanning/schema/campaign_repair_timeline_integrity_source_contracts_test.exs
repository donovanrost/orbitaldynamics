defmodule Orbital.Replanning.Schema.CampaignRepairTimelineIntegritySourceContractsTest do
  use ExUnit.Case, async: true

  @source_field "source_timeline_integrity_report"

  setup do
    artifact = read_json!("study_results/leo_constellation_campaign_repair_v2.json")
    source_report = read_json!("study_results/timeline_integrity_report_v2.json")

    artifact =
      artifact
      |> Map.drop(["operator_review_package", "scheduler_handoff_manifest"])
      |> Map.put(@source_field, source_report)

    %{artifact: artifact}
  end

  test "validates the optional V2 source timeline-integrity report", %{artifact: artifact} do
    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             Orbital.Artifact.Catalog.validate(artifact)

    assert {:ok, %{"schema_contract" => "timeline_integrity_report.v2"}} =
             artifact
             |> Map.fetch!(@source_field)
             |> Orbital.Artifact.Catalog.validate()

    assert {:ok, %{"schema_contract" => "campaign_repair.v3"}} =
             artifact
             |> Map.delete(@source_field)
             |> Orbital.Artifact.Catalog.validate()
  end

  test "rejects source integrity drift at the distinct V2 path", %{artifact: artifact} do
    invalid_count = put_in(artifact, [@source_field, "timeline_integrity_issue_count"], 99)

    assert {:error, count_report} = Orbital.Artifact.Catalog.validate(invalid_count)

    assert Enum.any?(
             count_report["errors"],
             &(&1["path"] == "$.#{@source_field}.timeline_integrity_issue_count")
           )

    invalid_shape = Map.put(artifact, @source_field, [])

    assert {:error, shape_report} = Orbital.Artifact.Catalog.validate(invalid_shape)
    assert Enum.any?(shape_report["errors"], &(&1["path"] == "$.#{@source_field}"))
  end

  test "exports the source timeline-integrity property" do
    assert {:ok, schema} = Orbital.Artifact.JsonExport.json_schema("campaign_repair.v3")
    assert get_in(schema, ["properties", @source_field, "type"]) == "object"
    assert get_in(schema, ["$defs", "timeline_integrity_report.v2", "type"]) == "object"
  end

  defp read_json!(path) do
    path
    |> File.read!()
    |> :json.decode()
  end
end
