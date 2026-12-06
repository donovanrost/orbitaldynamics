Code.require_file("../campaign_planner/support.exs", __DIR__)

defmodule OrbitalDynamics.Schema.CampaignRepairSourceLinkCapacityActualResolutionHandoffContractsTest do
  use ExUnit.Case, async: true

  alias OrbitalDynamics.CampaignPlanner.TestSupport

  @resolution_fields [
    {"unmatched_actual_throughput_contact_ids", "unmatched_actual_throughput_contact_count",
     ["missing_downlink"]},
    {"ambiguous_actual_throughput_contact_ids", "ambiguous_actual_throughput_contact_count",
     ["dup_downlink"]},
    {"unmatched_actual_completion_contact_ids", "unmatched_actual_completion_contact_count",
     ["missing_downlink"]},
    {"ambiguous_actual_completion_contact_ids", "ambiguous_actual_completion_contact_count",
     ["dup_downlink"]}
  ]

  setup_all do
    source_report = source_report()

    candidate_refresh =
      "study_results/candidate_refresh_v1.json"
      |> read_json!()
      |> put_in(
        ["candidate_refresh", "source_link_capacity_report"],
        [source_report]
      )

    repair =
      TestSupport.repair(
        %{"activities" => [], "candidate_activities" => []},
        realized_state: %{activities: []},
        current_epoch_s: 0.0,
        candidate_refresh: candidate_refresh
      )

    %{repair: repair, source_report: source_report}
  end

  test "validates Repair source link-capacity actual-resolution handoffs", %{
    repair: repair,
    source_report: source_report
  } do
    assert {:ok, %{"schema_version" => 3}} = Orbital.Artifact.Catalog.validate(repair)

    for {id_field, count_field, expected_ids} <- @resolution_fields do
      source = source(id_field)
      expected_evidence = expected_evidence(source_report, id_field, count_field)
      review_rows = source_review_rows(repair, source)
      import_rows = source_import_rows(repair, source)

      assert Enum.map(review_rows, & &1[id_field]) == [expected_ids]
      assert Enum.map(import_rows, & &1[id_field]) == [expected_ids]
      assert Enum.all?(review_rows, &(row_source(&1) == source))
      assert Enum.all?(import_rows, &(row_source(&1) == source))

      assert Enum.map(review_rows, & &1["source_link_capacity"]) == [expected_evidence]
      assert Enum.map(import_rows, & &1["source_link_capacity"]) == [expected_evidence]

      assert Enum.map(
               import_rows,
               &get_in(&1, ["source_review_row", "source_link_capacity"])
             ) == [expected_evidence]
    end
  end

  test "keeps additive source link-capacity actual-resolution handoffs optional", %{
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
          if resolution_row?(row),
            do: Map.delete(row, "source_link_capacity"),
            else: row
        end)
      end)
      |> update_in(["scheduler_handoff_manifest", "rows"], fn rows ->
        Enum.map(rows, fn row ->
          if resolution_row?(row) do
            row
            |> Map.delete("source_link_capacity")
            |> update_in(["source_review_row"], &Map.delete(&1, "source_link_capacity"))
          else
            row
          end
        end)
      end)

    assert {:ok, %{"schema_version" => 3}} = Orbital.Artifact.Catalog.validate(older)
  end

  test "rejects Repair source link-capacity actual-resolution handoff drift", %{
    repair: repair
  } do
    invalid_cases =
      Enum.flat_map(@resolution_fields, fn {id_field, _count_field, _expected_ids} ->
        source = source(id_field)
        review_index = source_review_index(repair, source)
        import_index = source_import_index(repair, source)
        wrong_source = source <> ".legacy"
        wrong_ids = ["legacy_contact"]

        review_copy_drift =
          repair
          |> put_in(
            ["operator_review_package", "rows", Access.at(review_index), id_field],
            wrong_ids
          )
          |> put_in(
            [
              "operator_review_package",
              "rows",
              Access.at(review_index),
              "source_link_capacity",
              id_field
            ],
            wrong_ids
          )

        cadence_copy_drift =
          repair
          |> put_in(
            ["scheduler_handoff_manifest", "rows", Access.at(import_index), id_field],
            wrong_ids
          )
          |> put_in(
            [
              "scheduler_handoff_manifest",
              "rows",
              Access.at(import_index),
              "source_link_capacity",
              id_field
            ],
            wrong_ids
          )
          |> put_in(
            [
              "scheduler_handoff_manifest",
              "rows",
              Access.at(import_index),
              "source_review_row",
              id_field
            ],
            wrong_ids
          )
          |> put_in(
            [
              "scheduler_handoff_manifest",
              "rows",
              Access.at(import_index),
              "source_review_row",
              "source_link_capacity",
              id_field
            ],
            wrong_ids
          )

        [
          {
            "$.operator_review_package.rows[#{review_index}].source",
            put_in(
              repair,
              ["operator_review_package", "rows", Access.at(review_index), "source"],
              wrong_source
            )
          },
          {
            "$.operator_review_package.rows[#{review_index}].source_link_capacity",
            review_copy_drift
          },
          {
            "$.scheduler_handoff_manifest.rows[#{import_index}].source",
            put_in(
              repair,
              ["scheduler_handoff_manifest", "rows", Access.at(import_index), "source"],
              wrong_source
            )
          },
          {
            "$.scheduler_handoff_manifest.rows[#{import_index}].source_review_row.source",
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
            )
          },
          {
            "$.scheduler_handoff_manifest.rows[#{import_index}].source_link_capacity",
            cadence_copy_drift
          },
          {
            "$.scheduler_handoff_manifest.rows[#{import_index}].source_review_row.source_link_capacity",
            cadence_copy_drift
          }
        ]
      end)

    eligibility_drift =
      Map.put(repair, "source_link_capacity_report", clean_resolution_report())

    invalid_cases =
      invalid_cases ++
        [
          {"$.operator_review_package.rows", eligibility_drift},
          {"$.scheduler_handoff_manifest.rows", eligibility_drift}
        ]

    for {expected_path, invalid} <- invalid_cases do
      assert {:error, report} = Orbital.Artifact.Catalog.validate(invalid)
      assert Enum.any?(report["errors"], &(&1["path"] == expected_path))
    end
  end

  defp source_report do
    Orbital.Contacts.ContactPlanning.LinkCapacity.report(
      [
        %{
          id: :unique_downlink,
          type: :downlink,
          ground_station_id: :equator_prime,
          estimated_throughput_mb: 100.0
        },
        %{
          id: :dup_downlink,
          type: :downlink,
          ground_station_id: :equator_prime,
          estimated_throughput_mb: 40.0
        },
        %{
          id: :dup_downlink,
          type: :downlink,
          ground_station_id: :equator_prime,
          estimated_throughput_mb: 60.0
        }
      ],
      [
        %{
          id: :unique_downlink,
          type: :downlink,
          ground_station_id: :equator_prime,
          status: :completed,
          actual_throughput_mb: 20.0,
          completed_fraction: 0.5
        },
        %{
          id: :missing_downlink,
          type: :downlink,
          ground_station_id: :equator_prime,
          status: :completed,
          actual_throughput_mb: 8.0,
          completed_fraction: 0.25
        },
        %{
          id: :dup_downlink,
          type: :downlink,
          ground_station_id: :equator_prime,
          status: :completed,
          actual_throughput_mb: 9.0,
          completed_fraction: 0.75
        }
      ],
      policy: %{required_downlink_mb: 50.0}
    )
  end

  defp clean_resolution_report do
    Orbital.Contacts.ContactPlanning.LinkCapacity.report(
      [
        %{
          id: :unique_downlink,
          type: :downlink,
          ground_station_id: :equator_prime,
          estimated_throughput_mb: 100.0
        }
      ],
      [
        %{
          id: :unique_downlink,
          type: :downlink,
          ground_station_id: :equator_prime,
          status: :completed,
          actual_throughput_mb: 20.0,
          completed_fraction: 0.5
        }
      ],
      policy: %{required_downlink_mb: 50.0}
    )
  end

  defp expected_evidence(report, id_field, count_field) do
    %{
      "schema_contract" => report["schema_contract"],
      "source" => report["source"],
      count_field => report[count_field],
      id_field => report[id_field]
    }
  end

  defp resolution_row?(row) do
    Enum.any?(@resolution_fields, fn {id_field, _count_field, _ids} ->
      row_source(row) == source(id_field)
    end)
  end

  defp source(id_field),
    do: "campaign_repair.source_link_capacity_report.#{id_field}"

  defp source_review_rows(repair, source) do
    Enum.filter(
      get_in(repair, ["operator_review_package", "rows"]),
      &(row_source(&1) == source)
    )
  end

  defp source_import_rows(repair, source) do
    Enum.filter(
      get_in(repair, ["scheduler_handoff_manifest", "rows"]),
      &(row_source(&1) == source)
    )
  end

  defp source_review_index(repair, source) do
    Enum.find_index(
      get_in(repair, ["operator_review_package", "rows"]),
      &(row_source(&1) == source)
    )
  end

  defp source_import_index(repair, source) do
    Enum.find_index(
      get_in(repair, ["scheduler_handoff_manifest", "rows"]),
      &(row_source(&1) == source)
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
