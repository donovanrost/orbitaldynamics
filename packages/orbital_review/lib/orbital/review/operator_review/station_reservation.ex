defmodule Orbital.Review.OperatorReview.StationReservation do
  @moduledoc false

  alias Orbital.Review.Families.Support.CandidateRefreshWalk

  import Orbital.Review.Families.Support.RowSupport,
    only: [build_package: 4, compact_map: 1, review_id: 1, stringify_keys: 1]

  alias Orbital.Review.Families.StationCalendar.OperatorPackage, as: StationCalendar

  def package(report) do
    {rows, source_artifact_id, provenance} = package_input(report)

    build_package(rows, "station_reservation_report.v2", source_artifact_id, provenance)
  end

  def package_input(report) do
    report = stringify_keys(report || %{})

    {
      report_rows(report),
      Map.get(report, "id") || Map.get(report, "source") || "station_reservation_report",
      Map.get(report, "provenance", %{})
    }
  end

  def report_rows(report, source \\ "station_reservation_report") do
    report = stringify_keys(report)

    rows(Map.get(report, "affected_contacts", []), "#{source}.affected_contacts") ++
      provider_contention_rows(
        Map.get(report, "provider_calendar_contention_groups", []),
        "#{source}.provider_calendar_contention_groups"
      )
  end

  def rows(
        rows,
        source \\ "station_reservation_report.affected_contacts"
      ) do
    rows
    |> StationCalendar.rows(source)
    |> Enum.map(fn row ->
      row
      |> Map.put(
        "id",
        review_id([
          "station_reservation",
          row["contact_id"] || row["subject_id"],
          row["station_reservation_id"]
        ])
      )
      |> Map.put("review_type", "station_reservation_review")
      |> Map.put("source", source)
      |> Map.put_new("required_operator_action", "review_station_reservation_overlap")
      |> Map.put_new("action", "review_station_reservation_overlap")
      |> Map.put("source_station_reservation", row["source_station_calendar_review"])
    end)
  end

  def provider_contention_rows(
        groups,
        source \\ "station_reservation_report.provider_calendar_contention_groups"
      ) do
    groups
    |> StationCalendar.provider_contention_rows(source)
    |> Enum.map(fn row ->
      row
      |> Map.put(
        "id",
        review_id(["station_reservation_provider_contention", row["subject_id"]])
      )
      |> Map.put("review_type", "station_reservation_review")
      |> Map.put("source", source)
      |> Map.put_new("required_operator_action", "review_station_provider_contention")
      |> Map.put_new("action", "review_station_provider_contention")
      |> Map.put("source_station_reservation", row["source_station_calendar_provider_contention"])
    end)
  end

  @walk %{
    stringify: false,
    direct: [
      ["source_station_reservation_report"],
      ["station_reservation_report"],
      ["source_station_reservation_review_summary"],
      ["station_reservation_review_summary"],
      ["source_station_reservation_hold_summary"],
      ["station_reservation_hold_summary"],
      ["source_station_reservation_hold_import_readiness_summary"],
      ["station_reservation_hold_import_readiness_summary"]
    ],
    result_contract: "station_reservation_report.v2",
    result_keys: [
      ["source_station_reservation_report"],
      ["station_reservation_report"],
      ["source_station_reservation_review_summary"],
      ["station_reservation_review_summary"],
      ["source_station_reservation_hold_summary"],
      ["station_reservation_hold_summary"],
      ["source_station_reservation_hold_import_readiness_summary"],
      ["station_reservation_hold_import_readiness_summary"]
    ]
  }

  def candidate_refresh_rows(artifact),
    do: CandidateRefreshWalk.rows(artifact, @walk, &source_station_reservation_report_rows/2)

  def source_report_rows(reports, source),
    do: source_station_reservation_report_rows(reports, source)

  defp source_station_reservation_report_rows(reports, source) when is_list(reports) do
    reports
    |> Enum.with_index()
    |> Enum.flat_map(fn {report, index} ->
      source_station_reservation_report_rows(report, "#{source}[#{index}]")
    end)
  end

  defp source_station_reservation_report_rows(%{} = report, source) do
    report = stringify_keys(report)

    cond do
      station_reservation_review_summary?(report) ->
        source_station_reservation_report_rows_from_summary(report, source)

      station_reservation_hold_summary?(report) ->
        source_station_reservation_report_rows_from_summary(report, source)

      station_reservation_hold_import_readiness_summary?(report) ->
        source_station_reservation_report_rows_from_hold_import_readiness_summary(report, source)

      station_reservation_report?(report) ->
        rows(
          Map.get(report, "affected_contacts", []),
          "#{source}.affected_contacts"
        ) ++
          provider_contention_rows(
            Map.get(report, "provider_calendar_contention_groups", []),
            "#{source}.provider_calendar_contention_groups"
          )

      true ->
        []
    end
  end

  defp source_station_reservation_report_rows(_report, _source), do: []

  defp source_station_reservation_report_rows_from_summary(%{} = summary, source) do
    summary = stringify_keys(summary)

    {affected_rows, provider_rows} =
      summary
      |> Map.get("review_rows", [])
      |> List.wrap()
      |> Enum.filter(&is_map/1)
      |> Enum.map(&stringify_keys/1)
      |> Enum.map(&station_reservation_summary_row(&1, summary))
      |> Enum.split_with(fn row ->
        row["reservation_review_row_type"] != "provider_calendar_contention_group"
      end)

    rows(
      affected_rows,
      "#{source}.review_rows.affected_contacts"
    ) ++
      provider_contention_rows(
        provider_rows,
        "#{source}.review_rows.provider_calendar_contention_groups"
      )
  end

  defp station_reservation_summary_row(%{} = row, %{} = summary) do
    reservation_ids = Map.get(row, "reservation_ids", [])
    reservation_statuses = Map.get(row, "reservation_statuses", [])
    reserved_by = Map.get(row, "reserved_by", [])
    reservation_expires_at_s = Map.get(row, "reservation_expires_at_s", [])

    summary_context =
      %{
        "model" => summary["model"],
        "schema_contract" => summary["schema_contract"],
        "source_artifact_type" => summary["source_artifact_type"],
        "source" => summary["source"],
        "reservation_count" => summary["reservation_count"],
        "affected_contact_reservation_count" => summary["affected_contact_reservation_count"],
        "provider_calendar_contention_group_count" =>
          summary["provider_calendar_contention_group_count"],
        "reservation_review_status" => summary["reservation_review_status"],
        "reservation_expiration_count" => summary["reservation_expiration_count"],
        "earliest_reservation_expires_at_s" => summary["earliest_reservation_expires_at_s"],
        "reservation_expiration_status_counts" => summary["reservation_expiration_status_counts"],
        "reservation_ids_by_expiration_status" => summary["reservation_ids_by_expiration_status"],
        "expired_reservation_count" => summary["expired_reservation_count"],
        "active_reservation_count" => summary["active_reservation_count"],
        "missing_reservation_expiration_count" => summary["missing_reservation_expiration_count"],
        "review_reservation_ids" => summary["review_reservation_ids"],
        "reservation_hold_count" => summary["reservation_hold_count"],
        "reservation_hold_review_status" => summary["reservation_hold_review_status"],
        "reservation_hold_expiration_count" => summary["reservation_hold_expiration_count"],
        "earliest_reservation_hold_expires_at_s" =>
          summary["earliest_reservation_hold_expires_at_s"],
        "reservation_hold_expiration_status_counts" =>
          summary["reservation_hold_expiration_status_counts"],
        "reservation_hold_status_counts" => summary["reservation_hold_status_counts"],
        "reservation_hold_ids" => summary["reservation_hold_ids"],
        "reservation_hold_ids_by_expiration_status" =>
          summary["reservation_hold_ids_by_expiration_status"],
        "reservation_hold_ids_by_status" => summary["reservation_hold_ids_by_status"],
        "reservation_hold_ids_by_reserved_by" => summary["reservation_hold_ids_by_reserved_by"],
        "reservation_hold_ids_by_row_type" => summary["reservation_hold_ids_by_row_type"],
        "reservation_hold_contact_ids_by_expiration_status" =>
          summary["reservation_hold_contact_ids_by_expiration_status"],
        "review_contact_ids" => summary["review_contact_ids"],
        "model_limits" => summary["model_limits"],
        "assumptions" => summary["assumptions"]
      }
      |> compact_map()

    row
    |> Map.put_new("id", station_reservation_summary_row_id(row))
    |> Map.put_new("station_calendar_reservation_ids", reservation_ids)
    |> Map.put_new("station_calendar_reservation_statuses", reservation_statuses)
    |> Map.put_new("station_calendar_reserved_by", reserved_by)
    |> Map.put_new("station_calendar_reservation_expires_at_s", reservation_expires_at_s)
    |> Map.put_new("station_calendar_reservation_overlap_count", length(reservation_ids))
    |> Map.put_new("station_reservation_id", List.first(reservation_ids))
    |> Map.put_new("station_reserved_by", List.first(reserved_by))
    |> Map.put_new("station_reservation_status", List.first(reservation_statuses))
    |> Map.put_new("station_reservation_expires_at_s", List.first(reservation_expires_at_s))
    |> Map.put("station_reservation_summary_model", summary["model"])
    |> Map.put("station_reservation_summary_schema_contract", summary["schema_contract"])
    |> Map.put("station_reservation_summary_source", summary["source"])
    |> Map.put(
      "station_reservation_summary_source_artifact_type",
      summary["source_artifact_type"]
    )
    |> Map.put("station_reservation_hold_count", summary["reservation_hold_count"])
    |> Map.put("station_reservation_hold_ids", summary["reservation_hold_ids"])
    |> Map.put(
      "station_reservation_hold_contact_ids_by_expiration_status",
      summary["reservation_hold_contact_ids_by_expiration_status"]
    )
    |> Map.put("source_station_reservation_summary", summary_context)
    |> compact_map()
  end

  defp station_reservation_summary_row_id(%{} = row) do
    review_id([
      "station_reservation_summary",
      row["reservation_review_row_type"],
      row["contact_id"] || row["ground_station_id"],
      List.first(List.wrap(row["reservation_ids"]))
    ])
  end

  defp source_station_reservation_report_rows_from_hold_import_readiness_summary(
         %{} = summary,
         source
       ) do
    summary = stringify_keys(summary)

    {affected_rows, provider_rows} =
      summary
      |> Map.get("import_readiness_rows", [])
      |> List.wrap()
      |> Enum.filter(&is_map/1)
      |> Enum.map(&stringify_keys/1)
      |> Enum.map(&station_reservation_hold_import_readiness_row(&1, summary))
      |> Enum.split_with(fn row ->
        row["reservation_review_row_type"] != "provider_calendar_contention_group"
      end)

    rows(
      affected_rows,
      "#{source}.import_readiness_rows.affected_contacts"
    ) ++
      provider_contention_rows(
        provider_rows,
        "#{source}.import_readiness_rows.provider_calendar_contention_groups"
      )
  end

  defp station_reservation_hold_import_readiness_row(%{} = row, %{} = summary) do
    assumptions = stringify_keys(Map.get(summary, "assumptions", %{}))
    reservation_ids = Map.get(row, "reservation_ids", [])
    reservation_statuses = Map.get(row, "reservation_statuses", [])
    reserved_by = Map.get(row, "reserved_by", [])

    summary_context =
      %{
        "model" => summary["model"],
        "source_artifact_type" => summary["source_artifact_type"],
        "source" => summary["source"],
        "reservation_hold_count" => summary["reservation_hold_count"],
        "import_readiness_status" => summary["import_readiness_status"],
        "import_classification" => summary["import_classification"],
        "ready_for_import_count" => summary["ready_for_import_count"],
        "review_required_before_import_count" => summary["review_required_before_import_count"],
        "no_import_required_count" => summary["no_import_required_count"],
        "reservation_hold_import_status_counts" =>
          summary["reservation_hold_import_status_counts"],
        "required_import_action_counts" => summary["required_import_action_counts"],
        "reservation_hold_ids" => summary["reservation_hold_ids"],
        "reservation_hold_ids_by_import_status" =>
          summary["reservation_hold_ids_by_import_status"],
        "reservation_hold_ids_by_required_import_action" =>
          summary["reservation_hold_ids_by_required_import_action"],
        "reservation_hold_ids_by_direction" => summary["reservation_hold_ids_by_direction"],
        "reservation_hold_ids_by_direction_and_ground_station_id" =>
          summary["reservation_hold_ids_by_direction_and_ground_station_id"],
        "reservation_hold_contact_ids_by_import_status" =>
          summary["reservation_hold_contact_ids_by_import_status"],
        "reservation_hold_contact_ids_by_expiration_status" =>
          summary["reservation_hold_contact_ids_by_expiration_status"],
        "reservation_hold_contact_ids_by_direction" =>
          summary["reservation_hold_contact_ids_by_direction"],
        "reservation_hold_contact_ids_by_direction_and_ground_station_id" =>
          summary["reservation_hold_contact_ids_by_direction_and_ground_station_id"],
        "model_limits" => summary["model_limits"],
        "assumptions" => summary["assumptions"]
      }
      |> compact_map()

    row
    |> Map.put_new("id", station_reservation_hold_import_readiness_row_id(row))
    |> Map.put_new("station_calendar_reservation_ids", reservation_ids)
    |> Map.put_new("station_calendar_reservation_statuses", reservation_statuses)
    |> Map.put_new("station_calendar_reserved_by", reserved_by)
    |> Map.put_new("station_calendar_reservation_overlap_count", length(reservation_ids))
    |> Map.put_new("station_reservation_id", List.first(reservation_ids))
    |> Map.put_new("station_reserved_by", List.first(reserved_by))
    |> Map.put_new("station_reservation_status", List.first(reservation_statuses))
    |> Map.put("station_reservation_hold_import_readiness_summary_model", summary["model"])
    |> Map.put("station_reservation_hold_import_readiness_source", summary["source"])
    |> Map.put(
      "station_reservation_hold_import_readiness_source_artifact_type",
      summary["source_artifact_type"]
    )
    |> Map.put(
      "station_reservation_hold_import_readiness_status",
      summary["import_readiness_status"]
    )
    |> Map.put(
      "station_reservation_hold_import_classification",
      summary["import_classification"]
    )
    |> Map.put("station_reservation_hold_count", summary["reservation_hold_count"])
    |> Map.put("station_reservation_hold_ids", summary["reservation_hold_ids"])
    |> Map.put(
      "station_reservation_hold_ids_by_import_status",
      summary["reservation_hold_ids_by_import_status"]
    )
    |> Map.put(
      "station_reservation_hold_ids_by_required_import_action",
      summary["reservation_hold_ids_by_required_import_action"]
    )
    |> Map.put(
      "station_reservation_hold_ids_by_direction",
      summary["reservation_hold_ids_by_direction"]
    )
    |> Map.put(
      "station_reservation_hold_ids_by_direction_and_ground_station_id",
      summary["reservation_hold_ids_by_direction_and_ground_station_id"]
    )
    |> Map.put(
      "station_reservation_hold_contact_ids_by_import_status",
      summary["reservation_hold_contact_ids_by_import_status"]
    )
    |> Map.put(
      "station_reservation_hold_contact_ids_by_expiration_status",
      summary["reservation_hold_contact_ids_by_expiration_status"]
    )
    |> Map.put(
      "station_reservation_hold_contact_ids_by_direction",
      summary["reservation_hold_contact_ids_by_direction"]
    )
    |> Map.put(
      "station_reservation_hold_contact_ids_by_direction_and_ground_station_id",
      summary["reservation_hold_contact_ids_by_direction_and_ground_station_id"]
    )
    |> Map.put(
      "station_reservation_hold_import_status_counts",
      summary["reservation_hold_import_status_counts"]
    )
    |> Map.put(
      "station_reservation_hold_required_import_action_counts",
      summary["required_import_action_counts"]
    )
    |> Map.put(
      "station_reservation_hold_import_execution_boundary",
      assumptions["execution_boundary"]
    )
    |> Map.put("station_reservation_hold_provider_write", assumptions["provider_write"])
    |> Map.put("station_reservation_hold_scheduler_write", assumptions["scheduler_write"])
    |> Map.put(
      "station_reservation_hold_reservation_acceptance",
      assumptions["reservation_acceptance"]
    )
    |> Map.put("source_station_reservation_hold_import_readiness_summary", summary_context)
    |> compact_map()
  end

  defp station_reservation_hold_import_readiness_row_id(%{} = row) do
    review_id([
      "station_reservation_hold_import_readiness",
      row["reservation_review_row_type"],
      row["contact_id"],
      List.first(List.wrap(row["reservation_ids"]))
    ])
  end

  defp station_reservation_hold_import_readiness_summary?(%{} = summary) do
    summary = stringify_keys(summary)

    summary["model"] == "artifact_only_station_reservation_hold_import_readiness_summary" and
      is_list(summary["import_readiness_rows"])
  end

  defp station_reservation_hold_import_readiness_summary?(_summary), do: false

  defp station_reservation_report?(%{} = report) do
    report = stringify_keys(report)

    report["schema_contract"] in [nil, "station_reservation_report.v2"] and
      (is_list(report["affected_contacts"]) or
         is_list(report["provider_calendar_contention_groups"]))
  end

  defp station_reservation_review_summary?(%{} = summary) do
    summary = stringify_keys(summary)

    summary["model"] == "artifact_only_station_reservation_review_summary" and
      summary["schema_contract"] in [nil, "station_reservation_review_summary.v2"] and
      is_list(summary["review_rows"])
  end

  defp station_reservation_review_summary?(_summary), do: false

  defp station_reservation_hold_summary?(%{} = summary) do
    summary = stringify_keys(summary)

    summary["model"] == "artifact_only_station_reservation_hold_summary" and
      summary["schema_contract"] in [nil, "station_reservation_hold_summary.v2"] and
      is_list(summary["review_rows"])
  end

  defp station_reservation_hold_summary?(_summary), do: false
end
