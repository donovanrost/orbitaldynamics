Code.require_file("../campaign_planner/support.exs", __DIR__)

defmodule OrbitalDynamics.Schema.CampaignRepairSourceTimelineActivityLifecycleStateHandoffContractsTest do
  use ExUnit.Case, async: true

  alias OrbitalDynamics.CampaignPlanner.TestSupport

  @repair_source_prefix "campaign_repair.source_timeline_activity_lifecycle_states"

  setup_all do
    source_state = read_json!("study_results/timeline_activity_lifecycle_state_v2.json")

    canonical_state =
      source_state
      |> :json.encode()
      |> IO.iodata_to_binary()
      |> String.replace("cmd_provider", "cmd_canonical_lifecycle")
      |> :json.decode()

    candidate_refresh =
      "study_results/candidate_refresh_v1.json"
      |> read_json!()
      |> put_in(
        ["candidate_refresh", "source_timeline_activity_lifecycle_state"],
        [source_state]
      )
      |> put_in(
        ["candidate_refresh", "timeline_activity_lifecycle_state"],
        canonical_state
      )

    repair =
      TestSupport.repair(
        %{"activities" => [], "candidate_activities" => []},
        realized_state: %{activities: []},
        current_epoch_s: 0.0,
        candidate_refresh: candidate_refresh
      )

    %{repair: repair}
  end

  test "validates Repair source timeline activity-lifecycle-state handoffs in producer order", %{
    repair: repair
  } do
    assert {:ok, %{"schema_version" => 3}} = Orbital.Artifact.Catalog.validate(repair)

    expected = [
      {"#{@repair_source_prefix}[0].state", "timeline:cmd_provider"},
      {"#{@repair_source_prefix}[1].state", "timeline:cmd_canonical_lifecycle"}
    ]

    assert expected ==
             repair
             |> get_in(["operator_review_package", "rows"])
             |> Enum.filter(&lifecycle_source?/1)
             |> Enum.map(&{row_source(&1), &1["timeline_id"]})

    assert expected ==
             repair
             |> get_in(["scheduler_handoff_manifest", "rows"])
             |> Enum.filter(&lifecycle_source?/1)
             |> Enum.map(&{row_source(&1), &1["timeline_id"]})
  end

  test "keeps additive source timeline activity-lifecycle-state handoffs optional", %{
    repair: repair
  } do
    assert {:ok, %{"schema_version" => 3}} =
             repair
             |> Map.drop(["operator_review_package", "scheduler_handoff_manifest"])
             |> Orbital.Artifact.Catalog.validate()

    older =
      repair
      |> update_in(["operator_review_package", "rows"], fn rows ->
        Enum.map(rows, fn row ->
          if lifecycle_source?(row),
            do: Map.delete(row, "source_timeline_lifecycle_state"),
            else: row
        end)
      end)
      |> update_in(["scheduler_handoff_manifest", "rows"], fn rows ->
        Enum.map(rows, fn row ->
          if lifecycle_source?(row) do
            row
            |> Map.delete("source_timeline_lifecycle_state")
            |> update_in(
              ["source_review_row"],
              &Map.delete(&1, "source_timeline_lifecycle_state")
            )
          else
            row
          end
        end)
      end)

    assert {:ok, %{"schema_version" => 3}} = Orbital.Artifact.Catalog.validate(older)
  end

  test "rejects Repair source timeline activity-lifecycle-state handoff drift", %{
    repair: repair
  } do
    review_index = lifecycle_review_index(repair)
    import_index = lifecycle_import_index(repair)
    second_source = "#{@repair_source_prefix}[1].state"

    review_count_drift =
      put_in(
        repair,
        ["operator_review_package", "rows", Access.at(review_index), "source"],
        "campaign_repair.source_timeline_activity_lifecycle_state"
      )

    cadence_count_drift =
      put_in(
        repair,
        ["scheduler_handoff_manifest", "rows", Access.at(import_index), "source"],
        "campaign_repair.source_timeline_activity_lifecycle_state"
      )

    review_index_drift =
      put_in(
        repair,
        ["operator_review_package", "rows", Access.at(review_index), "source"],
        second_source
      )

    cadence_index_drift =
      update_in(
        repair,
        ["scheduler_handoff_manifest", "rows", Access.at(import_index)],
        fn row ->
          row
          |> Map.put("source", second_source)
          |> put_in(["source_review_row", "source"], second_source)
        end
      )

    review_copy_drift =
      put_in(
        repair,
        [
          "operator_review_package",
          "rows",
          Access.at(review_index),
          "source_timeline_lifecycle_state",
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
          |> put_in(["source_timeline_lifecycle_state", "rank"], 99)
          |> put_in(["source_review_row", "source_timeline_lifecycle_state", "rank"], 99)
        end
      )

    stale_handoffs = Map.delete(repair, "source_timeline_activity_lifecycle_states")

    stale_indexed_handoffs =
      update_in(repair, ["source_timeline_activity_lifecycle_states"], &Enum.take(&1, 1))

    invalid_cases = [
      {"$.operator_review_package.rows", review_count_drift},
      {"$.scheduler_handoff_manifest.rows", cadence_count_drift},
      {"$.operator_review_package.rows[#{review_index}].source", review_index_drift},
      {"$.scheduler_handoff_manifest.rows[#{import_index}].source", cadence_index_drift},
      {"$.scheduler_handoff_manifest.rows[#{import_index}].source_review_row.source",
       cadence_index_drift},
      {"$.operator_review_package.rows[#{review_index}].source_timeline_lifecycle_state",
       review_copy_drift},
      {"$.scheduler_handoff_manifest.rows[#{import_index}].source_timeline_lifecycle_state",
       cadence_copy_drift},
      {"$.scheduler_handoff_manifest.rows[#{import_index}].source_review_row.source_timeline_lifecycle_state",
       cadence_copy_drift},
      {"$.operator_review_package.rows", stale_handoffs},
      {"$.scheduler_handoff_manifest.rows", stale_handoffs},
      {"$.operator_review_package.rows", stale_indexed_handoffs},
      {"$.scheduler_handoff_manifest.rows", stale_indexed_handoffs}
    ]

    for {expected_path, invalid} <- invalid_cases do
      assert {:error, report} = Orbital.Artifact.Catalog.validate(invalid)
      assert Enum.any?(report["errors"], &(&1["path"] == expected_path))
    end
  end

  defp lifecycle_review_index(repair) do
    Enum.find_index(
      get_in(repair, ["operator_review_package", "rows"]),
      &(Map.get(&1, "review_type") == "timeline_lifecycle_state_review" and
          row_source(&1) == "#{@repair_source_prefix}[0].state")
    )
  end

  defp lifecycle_import_index(repair) do
    Enum.find_index(
      get_in(repair, ["scheduler_handoff_manifest", "rows"]),
      &(Map.get(&1, "source_review_type") == "timeline_lifecycle_state_review" and
          row_source(&1) == "#{@repair_source_prefix}[0].state")
    )
  end

  defp lifecycle_source?(row) do
    String.starts_with?(row_source(row) || "", @repair_source_prefix <> "[")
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
