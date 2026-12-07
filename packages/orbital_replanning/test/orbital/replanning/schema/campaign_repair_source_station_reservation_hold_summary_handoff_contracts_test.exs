defmodule Orbital.Replanning.Schema.CampaignRepairSourceStationReservationHoldSummaryHandoffContractsTest do
  use ExUnit.Case, async: true

  alias Orbital.Review.HandoffManifest
  alias Orbital.Review.OperatorReview
  alias Orbital.Review.OperatorReview.StationReservation

  @source "campaign_repair.source_station_reservation_hold_summary"

  setup_all do
    source_summary = read_json!("study_results/station_reservation_hold_summary_v2.json")

    repair =
      "study_results/leo_constellation_campaign_repair_v2.json"
      |> read_json!()
      |> Map.drop(["operator_review_package", "scheduler_handoff_manifest"])
      |> Map.put("source_station_reservation_hold_summary", source_summary)

    repair =
      Map.put(repair, "operator_review_package", OperatorReview.from_repair_artifact(repair))

    repair =
      Map.put(repair, "scheduler_handoff_manifest", HandoffManifest.from_repair_artifact(repair))

    expected_rows = StationReservation.source_report_rows(source_summary, @source)

    %{repair: repair, expected_rows: expected_rows}
  end

  test "validates exact hold-review eligibility, order, identity, and summary evidence", %{
    repair: repair,
    expected_rows: expected_rows
  } do
    assert {:ok, %{"schema_version" => 3}} = Orbital.Artifact.Catalog.validate(repair)

    review_rows = source_review_rows(repair)
    import_rows = source_import_rows(repair)

    assert Enum.map(review_rows, &{&1["source"], &1["subject_id"]}) ==
             Enum.map(expected_rows, &{&1["source"], &1["subject_id"]})

    assert Enum.map(import_rows, &{row_source(&1), &1["subject_id"]}) ==
             Enum.map(expected_rows, &{&1["source"], &1["subject_id"]})

    assert Enum.map(review_rows, & &1["source_station_reservation"]) ==
             Enum.map(expected_rows, & &1["source_station_reservation"])

    assert Enum.map(
             import_rows,
             &get_in(&1, ["source_review_row", "source_station_reservation"])
           ) == Enum.map(expected_rows, & &1["source_station_reservation"])
  end

  test "keeps additive review packages and source copies optional", %{repair: repair} do
    assert {:ok, %{"schema_version" => 3}} =
             repair
             |> Map.drop(["operator_review_package", "scheduler_handoff_manifest"])
             |> Orbital.Artifact.Catalog.validate()

    older =
      repair
      |> update_in(["operator_review_package", "rows"], fn rows ->
        Enum.map(rows, &drop_source_copy/1)
      end)
      |> update_in(["scheduler_handoff_manifest", "rows"], fn rows ->
        Enum.map(rows, fn row ->
          if source_summary_row?(row) do
            row
            |> drop_source_copy()
            |> update_in(["source_review_row"], &drop_source_copy/1)
          else
            row
          end
        end)
      end)

    assert {:ok, %{"schema_version" => 3}} = Orbital.Artifact.Catalog.validate(older)
  end

  test "rejects source hold-summary identity drift at every produced path", %{
    repair: repair
  } do
    review_index = source_review_index(repair)
    import_index = source_import_index(repair)
    wrong_source = @source <> ".legacy"

    invalid_cases = [
      {"$.operator_review_package.rows[#{review_index}].source",
       put_in(
         repair,
         ["operator_review_package", "rows", Access.at(review_index), "source"],
         wrong_source
       )},
      {"$.scheduler_handoff_manifest.rows[#{import_index}].source_review_row.source",
       put_in(
         repair,
         [
           "scheduler_handoff_manifest",
           "rows",
           Access.at(import_index),
           "source_review_row",
           "source"
         ],
         wrong_source
       )}
    ]

    for {expected_path, invalid} <- invalid_cases do
      assert {:error, report} = Orbital.Artifact.Catalog.validate(invalid)
      assert Enum.any?(report["errors"], &(&1["path"] == expected_path))
    end
  end

  test "rejects source hold-summary copy drift at every evidence path", %{
    repair: repair
  } do
    review_index = source_review_index(repair)
    import_index = source_import_index(repair)

    invalid_cases = [
      {"$.operator_review_package.rows[#{review_index}].source_station_reservation",
       put_in(
         repair,
         hold_count_path("operator_review_package", review_index, false),
         99
       )},
      {"$.scheduler_handoff_manifest.rows[#{import_index}].source_station_reservation",
       put_in(
         repair,
         hold_count_path("scheduler_handoff_manifest", import_index, false),
         99
       )},
      {"$.scheduler_handoff_manifest.rows[#{import_index}].source_review_row.source_station_reservation",
       put_in(
         repair,
         hold_count_path("scheduler_handoff_manifest", import_index, true),
         99
       )}
    ]

    for {expected_path, invalid} <- invalid_cases do
      assert {:error, report} = Orbital.Artifact.Catalog.validate(invalid)
      assert Enum.any?(report["errors"], &(&1["path"] == expected_path))
    end
  end

  test "rejects coordinated hold-count drift, missing rows, and stale handoffs", %{
    repair: repair
  } do
    review_index = source_review_index(repair)
    import_index = source_import_index(repair)

    coordinated_drift =
      repair
      |> update_in(
        ["operator_review_package", "rows", Access.at(review_index)],
        &put_hold_count_drift(&1, false)
      )
      |> update_in(
        ["scheduler_handoff_manifest", "rows", Access.at(import_index)],
        &put_hold_count_drift(&1, true)
      )

    missing_review =
      update_in(repair, ["operator_review_package", "rows"], fn rows ->
        List.delete_at(rows, review_index)
      end)

    missing_import =
      update_in(repair, ["scheduler_handoff_manifest", "rows"], fn rows ->
        List.delete_at(rows, import_index)
      end)

    stale_handoffs = Map.delete(repair, "source_station_reservation_hold_summary")

    invalid_cases = [
      {"$.operator_review_package.rows[#{review_index}].source_station_reservation",
       coordinated_drift},
      {"$.scheduler_handoff_manifest.rows[#{import_index}].source_review_row.source_station_reservation",
       coordinated_drift},
      {"$.operator_review_package.rows", missing_review},
      {"$.scheduler_handoff_manifest.rows", missing_import},
      {"$.operator_review_package.rows", stale_handoffs},
      {"$.scheduler_handoff_manifest.rows", stale_handoffs}
    ]

    for {expected_path, invalid} <- invalid_cases do
      assert {:error, report} = Orbital.Artifact.Catalog.validate(invalid)
      assert Enum.any?(report["errors"], &(&1["path"] == expected_path))
    end
  end

  defp put_hold_count_drift(row, nested?) do
    row =
      put_in(
        row,
        [
          "source_station_reservation",
          "source_station_reservation_summary",
          "reservation_hold_count"
        ],
        99
      )

    if nested? do
      put_in(
        row,
        [
          "source_review_row",
          "source_station_reservation",
          "source_station_reservation_summary",
          "reservation_hold_count"
        ],
        99
      )
    else
      row
    end
  end

  defp hold_count_path(package, index, nested?) do
    prefix = [package, "rows", Access.at(index)]

    evidence_path =
      if nested?,
        do: ["source_review_row", "source_station_reservation"],
        else: ["source_station_reservation"]

    prefix ++ evidence_path ++ ["source_station_reservation_summary", "reservation_hold_count"]
  end

  defp drop_source_copy(row) do
    if source_summary_row?(row),
      do: Map.delete(row, "source_station_reservation"),
      else: row
  end

  defp source_review_rows(repair) do
    Enum.filter(get_in(repair, ["operator_review_package", "rows"]), &source_summary_row?/1)
  end

  defp source_import_rows(repair) do
    Enum.filter(get_in(repair, ["scheduler_handoff_manifest", "rows"]), &source_summary_row?/1)
  end

  defp source_review_index(repair) do
    Enum.find_index(get_in(repair, ["operator_review_package", "rows"]), &source_summary_row?/1)
  end

  defp source_import_index(repair) do
    Enum.find_index(
      get_in(repair, ["scheduler_handoff_manifest", "rows"]),
      &source_summary_row?/1
    )
  end

  defp source_summary_row?(row) do
    case row_source(row) do
      source when is_binary(source) -> String.starts_with?(source, @source)
      _source -> false
    end
  end

  defp row_source(row) do
    Map.get(row, "source") || get_in(row, ["source_review_row", "source"])
  end

  defp read_json!(path) do
    path
    |> File.read!()
    |> :json.decode()
  end
end
