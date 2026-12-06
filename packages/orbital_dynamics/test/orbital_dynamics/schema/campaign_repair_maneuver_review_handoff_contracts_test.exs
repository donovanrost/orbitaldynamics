Code.require_file("../campaign_planner/support.exs", __DIR__)

defmodule OrbitalDynamics.Schema.CampaignRepairManeuverReviewHandoffContractsTest do
  use ExUnit.Case, async: true

  alias OrbitalDynamics.CampaignPlanner.TestSupport

  @repair_source_maneuver_review "campaign_repair.source_maneuver_review_report.rows"

  setup_all do
    source_report = read_json!("study_results/maneuver_review_report_v2.json")

    candidate_refresh =
      "study_results/candidate_refresh_v1.json"
      |> read_json!()
      |> put_in(["candidate_refresh", "source_maneuver_review_report"], source_report)

    repair =
      TestSupport.repair(
        %{"activities" => [], "candidate_activities" => []},
        realized_state: %{activities: []},
        current_epoch_s: 0.0,
        candidate_refresh: candidate_refresh
      )

    %{repair: repair}
  end

  test "validates Repair source maneuver-review handoffs", %{repair: repair} do
    assert {:ok, %{"schema_version" => 3}} = Orbital.Artifact.Catalog.validate(repair)

    assert ["trim_burn"] ==
             repair
             |> get_in(["operator_review_package", "rows"])
             |> Enum.filter(&(row_source(&1) == @repair_source_maneuver_review))
             |> Enum.map(& &1["maneuver_id"])

    assert ["trim_burn"] ==
             repair
             |> get_in(["scheduler_handoff_manifest", "rows"])
             |> Enum.filter(&(row_source(&1) == @repair_source_maneuver_review))
             |> Enum.map(& &1["maneuver_id"])
  end

  test "keeps additive source maneuver-review handoffs optional", %{repair: repair} do
    assert {:ok, %{"schema_version" => 3}} =
             repair
             |> Map.drop(["operator_review_package", "scheduler_handoff_manifest"])
             |> Orbital.Artifact.Catalog.validate()

    review_index = maneuver_review_index(repair)
    import_index = maneuver_import_index(repair)

    older =
      repair
      |> update_in(
        ["operator_review_package", "rows", Access.at(review_index)],
        &Map.delete(&1, "source_maneuver_review")
      )
      |> update_in(
        ["scheduler_handoff_manifest", "rows", Access.at(import_index)],
        fn row ->
          row
          |> Map.delete("source_maneuver_review")
          |> update_in(["source_review_row"], &Map.delete(&1, "source_maneuver_review"))
        end
      )

    assert {:ok, %{"schema_version" => 3}} = Orbital.Artifact.Catalog.validate(older)
  end

  test "rejects Repair source maneuver-review handoff drift", %{repair: repair} do
    review_index = maneuver_review_index(repair)
    import_index = maneuver_import_index(repair)

    review_count_drift =
      put_in(
        repair,
        ["operator_review_package", "rows", Access.at(review_index), "source"],
        "source_maneuver_review_report.rows"
      )

    cadence_count_drift =
      put_in(
        repair,
        [
          "scheduler_handoff_manifest",
          "rows",
          Access.at(import_index),
          "source_review_row",
          "source"
        ],
        "source_maneuver_review_report.rows"
      )

    review_copy_drift =
      put_in(
        repair,
        [
          "operator_review_package",
          "rows",
          Access.at(review_index),
          "source_maneuver_review",
          "rank"
        ],
        99
      )

    cadence_copy_drift =
      update_in(
        repair,
        ["scheduler_handoff_manifest", "rows", Access.at(import_index)],
        fn row ->
          row
          |> put_in(["source_maneuver_review", "rank"], 99)
          |> put_in(["source_review_row", "source_maneuver_review", "rank"], 99)
        end
      )

    stale_handoffs = Map.delete(repair, "source_maneuver_review_report")

    invalid_cases = [
      {"$.operator_review_package.rows", review_count_drift},
      {"$.scheduler_handoff_manifest.rows", cadence_count_drift},
      {"$.operator_review_package.rows[#{review_index}].source_maneuver_review",
       review_copy_drift},
      {"$.scheduler_handoff_manifest.rows[#{import_index}].source_maneuver_review",
       cadence_copy_drift},
      {"$.scheduler_handoff_manifest.rows[#{import_index}].source_review_row.source_maneuver_review",
       cadence_copy_drift},
      {"$.operator_review_package.rows", stale_handoffs},
      {"$.scheduler_handoff_manifest.rows", stale_handoffs}
    ]

    for {expected_path, invalid} <- invalid_cases do
      assert {:error, report} = Orbital.Artifact.Catalog.validate(invalid)
      assert Enum.any?(report["errors"], &(&1["path"] == expected_path))
    end
  end

  defp maneuver_review_index(repair) do
    Enum.find_index(
      get_in(repair, ["operator_review_package", "rows"]),
      &(Map.get(&1, "review_type") == "maneuver_review" and
          row_source(&1) == @repair_source_maneuver_review)
    )
  end

  defp maneuver_import_index(repair) do
    Enum.find_index(
      get_in(repair, ["scheduler_handoff_manifest", "rows"]),
      &(Map.get(&1, "source_review_type") == "maneuver_review" and
          row_source(&1) == @repair_source_maneuver_review)
    )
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
