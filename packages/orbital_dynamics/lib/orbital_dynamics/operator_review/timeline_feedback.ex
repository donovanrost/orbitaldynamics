defmodule OrbitalDynamics.OperatorReview.TimelineFeedback do
  @moduledoc false

  alias Orbital.Lineage.Rows

  alias OrbitalDynamics.CampaignEvidence.Families.TimelineFeedback.ReviewRows,
    as: FamilyReviewRows

  import OrbitalDynamics.OperatorReview.RowSupport,
    only: [build_package: 4, review_id: 1, stringify_keys: 1]

  @feedback_exception_statuses ~w(missed failed canceled cancelled rejected)
  @feedback_variance_statuses ~w(partial delayed)
  @feedback_completion_statuses ~w(completed executed)

  def package(report) do
    {rows, source_artifact_id, provenance} = package_input(report)

    build_package(rows, "timeline_feedback_report.v1", source_artifact_id, provenance)
  end

  def package_input(report) do
    report = stringify_keys(report || %{})

    {
      rows(Map.get(report, "rows", [])),
      Map.get(report, "id") || "timeline_feedback_report",
      Map.get(report, "provenance", %{})
    }
  end

  def candidate_refresh_rows(artifact) do
    artifact = stringify_keys(artifact)

    direct_rows =
      [
        {"candidate_refresh.source_timeline_feedback_report",
         artifact["source_timeline_feedback_report"]},
        {"candidate_refresh.timeline_feedback_report", artifact["timeline_feedback_report"]}
      ]
      |> Enum.flat_map(fn {source, report_or_reports} ->
        source_report_rows(report_or_reports, source)
      end)

    direct_rows ++ candidate_refresh_result_artifact_rows(artifact)
  end

  def source_report_rows(reports, source) when is_list(reports) do
    reports
    |> Enum.with_index()
    |> Enum.flat_map(fn {report, index} ->
      source_report_rows(report, "#{source}[#{index}]")
    end)
  end

  def source_report_rows(%{} = report, source) do
    report
    |> stringify_keys()
    |> Map.get("rows", [])
    |> realized_timeline_feedback_rows()
    |> rows("#{source}.rows")
  end

  def source_report_rows(_report, _source), do: []

  def repair_rows(artifact, source) do
    artifact
    |> get_in(["source_timeline_feedback_report", "rows"])
    |> realized_timeline_feedback_rows()
    |> rows(source)
  end

  def strategy_rows(branches) do
    branches
    |> Enum.map(&stringify_keys/1)
    |> Enum.flat_map(fn branch ->
      branch_id = Map.get(branch, "branch_id")

      branch
      |> get_in(["repair_result", "source_timeline_feedback_report", "rows"])
      |> realized_timeline_feedback_rows()
      |> rows("campaign_strategy.branches.repair_result.source_timeline_feedback_report.rows")
      |> Enum.map(fn row ->
        row
        |> Map.put("branch_id", branch_id)
        |> Map.update("id", nil, &review_id(["strategy", branch_id, &1]))
      end)
    end)
  end

  defp candidate_refresh_result_artifact_rows(artifact) do
    [
      {"candidate_refresh.source_result_artifact", artifact["source_result_artifact"]},
      {"candidate_refresh.result_artifact", artifact["result_artifact"]}
    ]
    |> Enum.flat_map(fn {source, artifact_or_artifacts} ->
      result_artifact_rows(artifact_or_artifacts, source)
    end)
  end

  defp result_artifact_rows(artifacts, source) when is_list(artifacts) do
    artifacts
    |> Enum.with_index()
    |> Enum.flat_map(fn {artifact, index} ->
      result_artifact_rows(artifact, "#{source}[#{index}]")
    end)
  end

  defp result_artifact_rows(
         %{"schema_contract" => "timeline_feedback_report.v1"} = report,
         source
       ) do
    source_report_rows(report, source)
  end

  defp result_artifact_rows(%{} = artifact, source) do
    artifact = stringify_keys(artifact)

    [
      {"#{source}.source_timeline_feedback_report", artifact["source_timeline_feedback_report"]},
      {"#{source}.timeline_feedback_report", artifact["timeline_feedback_report"]}
    ]
    |> Enum.flat_map(fn {report_source, report_or_reports} ->
      source_report_rows(report_or_reports, report_source)
    end)
  end

  defp result_artifact_rows(_artifact, _source), do: []

  def rows(rows, source \\ "timeline_feedback_report.rows") do
    rows
    |> Enum.map(&stringify_keys/1)
    |> Enum.with_index(1)
    |> Enum.map(fn {row, index} ->
      {action, approval_status, reason} = feedback_review_decision(row)

      Rows.build(FamilyReviewRows.spec(), row, %{
        source: source,
        index: index,
        bound: %{action: action, approval_status: approval_status, reason: reason}
      })
    end)
  end

  defp realized_timeline_feedback_rows(nil), do: []

  defp realized_timeline_feedback_rows(rows) when is_list(rows) do
    rows
    |> Enum.map(&stringify_keys/1)
    |> Enum.reject(&(&1["status"] == "planned_only"))
  end

  defp realized_timeline_feedback_rows(_rows), do: []

  defp feedback_review_decision(%{"realized_match_count" => count})
       when is_number(count) and count > 1 do
    {"review_duplicate_realized_feedback", "operator_review_required",
     "multiple realized feedback rows match the same planned activity"}
  end

  defp feedback_review_decision(%{"match_strategy" => "ambiguous_timeline_id"} = row) do
    {"review_ambiguous_realized_feedback", "operator_review_required",
     feedback_reason(row, "realized feedback timeline id matches multiple planned activities")}
  end

  defp feedback_review_decision(%{"invalid_activity_input" => true} = row) do
    {"review_invalid_activity_input", "operator_review_required",
     feedback_reason(
       row,
       "planned feedback input is invalid: #{row["invalid_activity_input_reason"]}"
     )}
  end

  defp feedback_review_decision(%{"invalid_realized_feedback_input" => true} = row) do
    {"review_invalid_realized_feedback_input", "operator_review_required",
     invalid_realized_feedback_reason(row)}
  end

  defp feedback_review_decision(%{"invalid_cadence_import" => true} = row) do
    {"review_invalid_cadence_import", "operator_review_required",
     feedback_reason(row, "realized feedback Cadence import context is invalid")}
  end

  defp feedback_review_decision(%{"timeline_integrity_status" => "review_required"} = row) do
    {"review_timeline_integrity", "operator_review_required",
     feedback_reason(row, "planned activity has dependency or exclusivity integrity issues")}
  end

  defp feedback_review_decision(%{"status" => "planned_only"}) do
    {"review_missing_realization", "operator_review_required",
     "planned activity has no realized feedback row"}
  end

  defp feedback_review_decision(%{"status" => "realized_only"} = row) do
    {"review_unplanned_realization", "operator_review_required",
     feedback_reason(row, "realized feedback row has no planned activity")}
  end

  defp feedback_review_decision(
         %{"status" => "matched", "planned_operator_action" => "resolve_blocked_activity"} = row
       ) do
    {"resolve_blocked_activity", "operator_review_required",
     feedback_reason(row, blocked_feedback_reason(row))}
  end

  defp feedback_review_decision(
         %{"status" => "matched", "planned_operator_action" => "resolve_rejected_activity"} = row
       ) do
    {"resolve_rejected_activity", "operator_review_required",
     feedback_reason(row, "realized feedback arrived for rejected planned activity")}
  end

  defp feedback_review_decision(
         %{"feedback_kind" => "contact", "realized_status" => status} = row
       )
       when status in @feedback_exception_statuses do
    {"review_contact_exception", "operator_review_required",
     feedback_reason(row, "realized contact ended with #{status} status")}
  end

  defp feedback_review_decision(
         %{"feedback_kind" => "contact", "realized_status" => status} = row
       )
       when status in @feedback_variance_statuses do
    {"review_contact_variance", "operator_review_required",
     feedback_reason(row, "realized contact ended with #{status} status")}
  end

  defp feedback_review_decision(%{"feedback_kind" => "contact", "contact_success" => false} = row) do
    {"review_contact_exception", "operator_review_required",
     feedback_reason(row, "provider contact_success false despite completed status")}
  end

  defp feedback_review_decision(
         %{"feedback_kind" => "contact", "realized_status" => status} = row
       )
       when status in @feedback_completion_statuses do
    cond do
      contact_throughput_variance?(row) ->
        {"review_contact_variance", "operator_review_required",
         feedback_reason(row, "realized contact #{status} below planned throughput")}

      completed_fraction_variance?(row) ->
        {"review_contact_variance", "operator_review_required",
         feedback_reason(row, "realized contact #{status} with partial completion fraction")}

      contact_link_quality_variance?(row) ->
        {"review_contact_variance", "operator_review_required",
         feedback_reason(row, "realized contact #{status} with link quality variance")}

      realized_activity_identity_variance?(row) ->
        {"review_contact_variance", "operator_review_required",
         feedback_reason(
           row,
           "realized contact #{status} with planned/realized identity variance"
         )}

      realized_resource_availability_variance?(row) ->
        {"review_contact_variance", "operator_review_required",
         feedback_reason(
           row,
           "realized contact #{status} with planned/realized resource availability variance"
         )}

      timing_variance?(row) ->
        {"review_contact_variance", "operator_review_required",
         feedback_reason(row, "realized contact #{status} exceeded timing variance threshold")}

      missing_cadence_import?(row) ->
        {"prepare_cadence_import", "operator_review_required",
         feedback_reason(
           row,
           "realized contact #{status} but planned contact is missing Cadence import identity"
         )}

      true ->
        {"record_contact_completion", "not_required",
         feedback_reason(row, "realized contact #{status}")}
    end
  end

  defp feedback_review_decision(%{"feedback_kind" => kind, "realized_status" => status} = row)
       when kind in ["command", "health_check"] and status in @feedback_exception_statuses do
    {"review_command_exception", "operator_review_required",
     feedback_reason(row, "realized command activity ended with #{status} status")}
  end

  defp feedback_review_decision(%{"feedback_kind" => kind, "realized_status" => status} = row)
       when kind in ["command", "health_check"] and status in @feedback_variance_statuses do
    {"review_command_variance", "operator_review_required",
     feedback_reason(row, "realized command activity ended with #{status} status")}
  end

  defp feedback_review_decision(%{"feedback_kind" => kind, "command_success" => false} = row)
       when kind in ["command", "health_check"] do
    {"review_command_exception", "operator_review_required",
     feedback_reason(row, "provider command_success false despite completed status")}
  end

  defp feedback_review_decision(
         %{"feedback_kind" => "maneuver", "maneuver_success" => false} = row
       ) do
    {"review_maneuver_exception", "operator_review_required",
     feedback_reason(row, "provider maneuver_success false despite completed status")}
  end

  defp feedback_review_decision(%{"feedback_kind" => kind, "realized_status" => status} = row)
       when kind in ["command", "health_check"] and status in @feedback_completion_statuses do
    cond do
      realized_activity_identity_variance?(row) ->
        {"review_command_variance", "operator_review_required",
         feedback_reason(
           row,
           "realized command activity #{status} with planned/realized contact identity variance"
         )}

      realized_resource_availability_variance?(row) ->
        {"review_command_variance", "operator_review_required",
         feedback_reason(
           row,
           "realized command activity #{status} with planned/realized resource availability variance"
         )}

      timing_variance?(row) ->
        {"review_command_variance", "operator_review_required",
         feedback_reason(
           row,
           "realized command activity #{status} exceeded timing variance threshold"
         )}

      completed_fraction_variance?(row) ->
        {"review_command_variance", "operator_review_required",
         feedback_reason(
           row,
           "realized command activity #{status} with partial completion fraction"
         )}

      missing_cadence_import?(row) ->
        {"prepare_cadence_import", "operator_review_required",
         feedback_reason(
           row,
           "realized command activity #{status} but planned command is missing Cadence import identity"
         )}

      true ->
        {"record_command_completion", "not_required",
         feedback_reason(row, "realized command activity #{status}")}
    end
  end

  defp feedback_review_decision(%{"realized_status" => status} = row)
       when status in @feedback_exception_statuses do
    {"review_realized_exception", "operator_review_required",
     feedback_reason(row, "realized activity ended with #{status} status")}
  end

  defp feedback_review_decision(%{"realized_status" => status} = row)
       when status in @feedback_variance_statuses do
    {"review_realized_variance", "operator_review_required",
     feedback_reason(row, "realized activity ended with #{status} status")}
  end

  defp feedback_review_decision(%{"realized_status" => status} = row)
       when status in @feedback_completion_statuses do
    cond do
      completed_fraction_variance?(row) ->
        {"review_realized_variance", "operator_review_required",
         feedback_reason(row, "realized activity #{status} with partial completion fraction")}

      realized_activity_identity_variance?(row) ->
        {"review_realized_variance", "operator_review_required",
         feedback_reason(
           row,
           "realized activity #{status} with planned/realized identity variance"
         )}

      realized_resource_availability_variance?(row) ->
        {"review_realized_variance", "operator_review_required",
         feedback_reason(
           row,
           "realized activity #{status} with planned/realized resource availability variance"
         )}

      realized_maneuver_delta_v_variance?(row) ->
        {"review_realized_variance", "operator_review_required",
         feedback_reason(
           row,
           "realized maneuver activity #{status} with planned/realized delta-v variance"
         )}

      timing_variance?(row) ->
        {"review_realized_variance", "operator_review_required",
         feedback_reason(row, "realized activity #{status} exceeded timing variance threshold")}

      missing_cadence_import?(row) ->
        {"prepare_cadence_import", "operator_review_required",
         feedback_reason(
           row,
           "realized activity #{status} but planned activity is missing Cadence import identity"
         )}

      true ->
        {"record_realized_completion", "not_required",
         feedback_reason(row, "realized activity #{status}")}
    end
  end

  defp feedback_review_decision(%{"status" => status} = row) do
    {"review_realized_feedback", "operator_review_required",
     feedback_reason(row, "realized feedback row has #{status} reconciliation status")}
  end

  defp blocked_feedback_reason(%{
         "planned_operator_action_reason" => "activity_status_blocked_by_policy"
       }) do
    "realized feedback arrived for status-blocked planned activity"
  end

  defp blocked_feedback_reason(_row) do
    "realized feedback arrived for policy-blocked planned activity"
  end

  defp contact_throughput_variance?(row) do
    case row["throughput_completion_fraction"] do
      value when is_number(value) -> value < 1.0
      _value -> false
    end
  end

  defp completed_fraction_variance?(row) do
    case row["completed_fraction"] do
      value when is_number(value) -> value < 1.0
      _value -> false
    end
  end

  defp timing_variance?(%{"timing_variance_status" => "exceeds_threshold"}), do: true
  defp timing_variance?(_row), do: false

  defp contact_link_quality_variance?(row) do
    row["realized_carrier_lock"] == false or
      row["realized_symbol_lock"] == false or
      negative_number?(row["realized_link_margin_db"]) or
      link_quality_failure_status?(row["realized_link_quality_status"])
  end

  defp link_quality_failure_status?(status) when is_binary(status) do
    status
    |> normalize_status()
    |> then(
      &(&1 in [
          "below_threshold",
          "degraded",
          "failed",
          "link_failed",
          "lock_lost",
          "low_margin",
          "no_lock",
          "poor",
          "unusable"
        ])
    )
  end

  defp link_quality_failure_status?(_status), do: false

  defp negative_number?(value), do: is_number(value) and value < 0.0

  defp normalize_status(status) when is_binary(status) do
    status
    |> String.trim()
    |> String.downcase()
    |> String.replace(~r/[\s-]+/, "_")
  end

  defp normalize_status(status) when is_atom(status),
    do: status |> Atom.to_string() |> normalize_status()

  defp normalize_status(_status), do: nil

  defp realized_contact_identity_variance?(row) do
    Enum.any?(
      [
        row["direction_match_status"],
        row["ground_station_match_status"],
        row["source_window_match_status"],
        row["link_protocol_match_status"],
        row["frequency_band_match_status"],
        row["modulation_match_status"],
        row["coding_scheme_match_status"],
        row["polarization_match_status"]
      ],
      &(&1 == "mismatch")
    )
  end

  defp realized_activity_identity_variance?(row) do
    realized_contact_identity_variance?(row) or
      Enum.any?(
        [
          row["target_match_status"],
          row["collection_match_status"],
          row["product_match_status"],
          row["product_ids_match_status"],
          row["payload_match_status"],
          row["instrument_match_status"]
        ],
        &(&1 == "mismatch")
      )
  end

  defp realized_resource_availability_variance?(row) do
    Enum.any?(
      [
        row["spacecraft_available_match_status"],
        row["payload_available_match_status"],
        row["antenna_available_match_status"],
        row["degraded_match_status"],
        row["mode_match_status"]
      ],
      &(&1 == "mismatch")
    )
  end

  defp realized_maneuver_delta_v_variance?(%{"feedback_kind" => "maneuver"} = row) do
    row["delta_v_match_status"] == "mismatch"
  end

  defp realized_maneuver_delta_v_variance?(_row), do: false

  defp missing_cadence_import?(row), do: row["cadence_import_status"] == "missing"

  defp invalid_realized_feedback_reason(%{
         "invalid_realized_feedback_input_reason" => "unsupported_realized_status",
         "unsupported_realized_status" => status
       })
       when is_binary(status) and status != "" do
    "realized feedback input has unsupported status #{status}"
  end

  defp invalid_realized_feedback_reason(%{
         "invalid_realized_feedback_input_reason" => "missing_realized_status"
       }) do
    "realized feedback input is missing status"
  end

  defp invalid_realized_feedback_reason(row) do
    "realized feedback input is invalid: #{row["invalid_realized_feedback_input_reason"]}"
  end

  defp feedback_reason(%{"reason" => reason}, _fallback) when is_binary(reason) and reason != "",
    do: reason

  defp feedback_reason(_row, fallback), do: fallback
end
