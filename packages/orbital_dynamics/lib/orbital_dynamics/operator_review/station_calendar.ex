defmodule OrbitalDynamics.OperatorReview.StationCalendar do
  @moduledoc false

  alias OrbitalDynamics.CampaignEvidence.Families.StationCalendar.ProviderContentionReviewRows,
    as: FamilyProviderContentionReviewRows

  alias Orbital.Lineage.Rows
  alias OrbitalDynamics.CampaignEvidence.Families.StationCalendar.ReviewRows, as: FamilyReviewRows

  import OrbitalDynamics.OperatorReview.RowSupport,
    only: [
      build_package: 4,
      compact_map: 1,
      encode_value: 1,
      matched_policy_escalation: 1,
      review_id: 1,
      stringify_keys: 1
    ]

  def package(report) do
    {rows, source_artifact_id, provenance} = package_input(report)

    build_package(rows, "station_calendar_report.v1", source_artifact_id, provenance)
  end

  def package_input(report) do
    report = stringify_keys(report || %{})

    {
      report_rows(report),
      Map.get(report, "id") || get_in(report, ["assumptions", "source"]) ||
        "station_calendar_report",
      Map.get(report, "provenance", %{})
    }
  end

  def report_rows(report, source \\ "station_calendar_report") do
    report = stringify_keys(report)

    rows(Map.get(report, "affected_contacts", []), "#{source}.affected_contacts") ++
      provider_contention_rows(
        Map.get(report, "provider_calendar_contention_groups", []),
        "#{source}.provider_calendar_contention_groups"
      )
  end

  def rows(rows, source \\ "station_calendar_report.affected_contacts") do
    rows
    |> Enum.map(&stringify_keys/1)
    |> Enum.map(&normalize_station_calendar_status_fields/1)
    |> Enum.with_index(1)
    |> Enum.map(fn {row, index} ->
      action = row["required_operator_action"] || station_calendar_action(row)
      approval_status = row["approval_status"] || "operator_review_required"
      reason = row["operator_action_reason"] || station_calendar_reason(row)
      escalation = matched_policy_escalation(row)

      Rows.build(FamilyReviewRows.spec(), row, %{
        source: source,
        index: index,
        bound: %{
          action: action,
          approval_status: approval_status,
          reason: reason,
          escalation: escalation
        }
      })
    end)
  end

  def provider_contention_rows(
        groups,
        source \\ "station_calendar_report.provider_calendar_contention_groups"
      ) do
    groups
    |> Enum.map(&stringify_keys/1)
    |> Enum.with_index(1)
    |> Enum.map(fn {group, index} ->
      escalation = matched_policy_escalation(group)

      Rows.build(FamilyProviderContentionReviewRows.spec(), group, %{
        source: source,
        index: index,
        bound: %{escalation: escalation}
      })
    end)
  end

  def station_provider_contention_reason(%{
        "ground_station_id" => station_id,
        "entry_count" => entry_count
      }) do
    "review #{entry_count} overlapping provider calendar entries at #{station_id}"
  end

  def station_provider_contention_reason(_group) do
    "review overlapping provider calendar entries"
  end

  defp station_calendar_precedence_summary?(%{} = summary) do
    model = summary["model"] || summary[:model]
    schema_contract = summary["schema_contract"] || summary[:schema_contract]

    model == "artifact_only_station_calendar_precedence_summary" or
      schema_contract == "station_calendar_precedence_summary.v1"
  end

  defp station_calendar_precedence_summary?(_summary), do: false

  defp station_calendar_precedence_summary_rows(summary, source) do
    summary = stringify_keys(summary)
    context = station_calendar_precedence_summary_context(summary)

    if station_calendar_precedence_reviewable_summary?(summary) do
      [
        %{
          "id" =>
            review_id([
              "station_calendar_precedence_summary",
              stable_id_fragment(source),
              summary["source"] || summary["source_artifact_type"]
            ]),
          "review_type" => "station_calendar_review",
          "source" => source,
          "subject_id" =>
            summary["source"] ||
              summary["source_artifact_type"] ||
              "station_calendar_precedence_summary",
          "source_artifact_type" => summary["source_artifact_type"],
          "action" => "review_station_calendar",
          "required_operator_action" => "review_station_calendar",
          "approval_status" => "operator_review_required",
          "reason" => "review station calendar precedence summary",
          "station_calendar_precedence_review_status" => summary["precedence_review_status"],
          "station_calendar_precedence_affected_contact_count" =>
            summary["affected_contact_count"],
          "station_calendar_precedence_applied_availability_counts" =>
            summary["applied_availability_counts"],
          "station_calendar_precedence_overlap_availability_counts" =>
            summary["overlap_availability_counts"],
          "station_calendar_precedence_affected_contact_ids_by_applied_availability" =>
            summary["affected_contact_ids_by_applied_availability"],
          "station_calendar_precedence_affected_contact_ids_by_overlap_availability" =>
            summary["affected_contact_ids_by_overlap_availability"],
          "station_calendar_precedence_reserved_under_higher_precedence_contact_count" =>
            summary["reserved_under_higher_precedence_contact_count"],
          "station_calendar_precedence_reserved_under_higher_precedence_contact_ids" =>
            summary["reserved_under_higher_precedence_contact_ids"],
          "station_calendar_precedence_reserved_under_higher_precedence_contact_ids_by_applied_availability" =>
            summary["reserved_under_higher_precedence_contact_ids_by_applied_availability"],
          "station_calendar_precedence_reserved_overlap_contact_ids" =>
            summary["reserved_overlap_contact_ids"],
          "station_calendar_precedence_reduced_capacity_contact_ids" =>
            summary["reduced_capacity_contact_ids"],
          "station_calendar_precedence_unavailable_contact_ids" =>
            summary["unavailable_contact_ids"],
          "station_calendar_precedence_model_limits" => summary["model_limits"],
          "source_station_calendar_precedence_summary" => context
        }
        |> compact_map()
      ]
    else
      []
    end
  end

  defp station_calendar_precedence_reviewable_summary?(summary) do
    summary["precedence_review_status"] not in [nil, "passed", "importable"] or
      positive_report_count?(summary, "affected_contact_count") or
      positive_report_count?(summary, "reserved_under_higher_precedence_contact_count")
  end

  defp station_calendar_precedence_summary_context(summary) do
    summary
    |> Map.put_new("source_summary_schema_contract", summary["schema_contract"])
    |> Map.put_new("source_summary_model", summary["model"])
  end

  defp station_calendar_action(%{"provider_counteroffer_id" => id}) when is_binary(id),
    do: "review_provider_counteroffer"

  defp station_calendar_action(%{"provider_counteroffer_status" => status})
       when is_binary(status),
       do: "review_provider_counteroffer"

  defp station_calendar_action(%{"station_contention_status" => "reserved_overlap"}),
    do: "review_station_reservation_overlap"

  defp station_calendar_action(%{"station_calendar_reservation_overlap_count" => count})
       when is_number(count) and count > 0,
       do: "review_station_reservation_overlap"

  defp station_calendar_action(%{"station_availability" => "reserved"}),
    do: "review_station_reservation_overlap"

  defp station_calendar_action(%{"station_availability" => "reduced_capacity"}),
    do: "review_reduced_station_capacity"

  defp station_calendar_action(_row), do: "review_station_availability"

  defp station_calendar_reason(%{
         "provider_counteroffer_id" => counteroffer_id,
         "ground_station_id" => station
       })
       when is_binary(counteroffer_id) and is_binary(station) do
    "station #{station} provider counteroffer #{counteroffer_id} requires operator review"
  end

  defp station_calendar_reason(%{"provider_counteroffer_id" => counteroffer_id})
       when is_binary(counteroffer_id),
       do: "provider counteroffer #{counteroffer_id} requires operator review"

  defp station_calendar_reason(%{
         "station_availability" => availability,
         "ground_station_id" => station
       })
       when is_binary(availability) and is_binary(station) do
    "station #{station} calendar reports #{availability}"
  end

  defp station_calendar_reason(%{"station_availability" => availability})
       when is_binary(availability),
       do: "station calendar reports #{availability}"

  defp station_calendar_reason(_row), do: "station calendar row requires operator review"

  defp normalize_station_calendar_status_fields(%{} = row) do
    row
    |> normalize_station_calendar_status_field("availability")
    |> normalize_station_calendar_status_field("status")
    |> normalize_station_calendar_status_field("station_availability")
    |> normalize_station_calendar_status_field("station_calendar_status")
    |> normalize_station_calendar_status_field("station_contention_status")
    |> normalize_station_calendar_status_field("reservation_status")
    |> normalize_station_calendar_status_field("station_reservation_status")
    |> normalize_station_calendar_status_field("reservation_match_status")
    |> normalize_station_calendar_status_field("station_reservation_match_status")
    |> normalize_station_calendar_status_field("station_calendar_overlap_availabilities")
    |> normalize_station_calendar_status_field("station_calendar_reservation_statuses")
    |> normalize_nested_station_calendar_status_field("source_station_calendar_entry")
    |> normalize_nested_station_calendar_status_field("source_station_calendar_overlaps")
  end

  defp normalize_station_calendar_status_fields(value), do: value

  defp normalize_nested_station_calendar_status_field(row, field) do
    case Map.fetch(row, field) do
      {:ok, value} -> Map.put(row, field, normalize_station_calendar_status_value(value))
      :error -> row
    end
  end

  defp normalize_station_calendar_status_field(row, field) do
    case Map.fetch(row, field) do
      {:ok, value} -> Map.put(row, field, normalize_station_calendar_status_value(value))
      :error -> row
    end
  end

  defp normalize_station_calendar_status_value(values) when is_list(values) do
    Enum.map(values, &normalize_station_calendar_status_value/1)
  end

  defp normalize_station_calendar_status_value(%{} = value) do
    normalize_station_calendar_status_fields(value)
  end

  defp normalize_station_calendar_status_value(value) when is_binary(value) do
    value
    |> String.trim()
    |> String.downcase()
    |> String.replace(~r/[\s-]+/, "_")
  end

  defp normalize_station_calendar_status_value(value) when is_atom(value) do
    value
    |> Atom.to_string()
    |> normalize_station_calendar_status_value()
  end

  defp normalize_station_calendar_status_value(value), do: value

  def candidate_refresh_rows(artifact) do
    direct_rows =
      [
        {"candidate_refresh.source_station_calendar_report",
         artifact["source_station_calendar_report"]},
        {"candidate_refresh.station_calendar_report", artifact["station_calendar_report"]},
        {"candidate_refresh.accepted_planning_state.source_station_calendar_precedence_summary",
         get_in(artifact, [
           "accepted_planning_state",
           "source_station_calendar_precedence_summary"
         ])},
        {"candidate_refresh.accepted_planning_state.station_calendar_precedence_summary",
         get_in(artifact, [
           "accepted_planning_state",
           "station_calendar_precedence_summary"
         ])},
        {"candidate_refresh.mission_state.source_station_calendar_precedence_summary",
         get_in(artifact, [
           "mission_state",
           "source_station_calendar_precedence_summary"
         ])},
        {"candidate_refresh.mission_state.station_calendar_precedence_summary",
         get_in(artifact, [
           "mission_state",
           "station_calendar_precedence_summary"
         ])},
        {"candidate_refresh.source_station_calendar_precedence_summary",
         artifact["source_station_calendar_precedence_summary"]},
        {"candidate_refresh.station_calendar_precedence_summary",
         artifact["station_calendar_precedence_summary"]}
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
    report = stringify_keys(report)

    if station_calendar_precedence_summary?(report) do
      station_calendar_precedence_summary_rows(report, source)
    else
      rows(
        Map.get(report, "affected_contacts", []),
        "#{source}.affected_contacts"
      ) ++
        provider_contention_rows(
          Map.get(report, "provider_calendar_contention_groups", []),
          "#{source}.provider_calendar_contention_groups"
        )
    end
  end

  def source_report_rows(_report, _source), do: []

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
         %{"schema_contract" => "station_calendar_report.v1"} = report,
         source
       ) do
    source_report_rows(report, source)
  end

  defp result_artifact_rows(%{} = artifact, source) do
    artifact = stringify_keys(artifact)

    [
      {"#{source}.source_station_calendar_report", artifact["source_station_calendar_report"]},
      {"#{source}.station_calendar_report", artifact["station_calendar_report"]},
      {"#{source}.source_station_calendar_precedence_summary",
       artifact["source_station_calendar_precedence_summary"]},
      {"#{source}.station_calendar_precedence_summary",
       artifact["station_calendar_precedence_summary"]}
    ]
    |> Enum.flat_map(fn {report_source, report_or_reports} ->
      source_report_rows(report_or_reports, report_source)
    end)
  end

  defp result_artifact_rows(_artifact, _source), do: []

  defp stable_id_fragment(nil), do: nil

  defp stable_id_fragment(value) when is_binary(value) do
    value
    |> String.replace(~r/[^A-Za-z0-9._:@-]/, "_")
    |> String.trim("_")
    |> case do
      "" ->
        "root"

      fragment ->
        if Regex.match?(~r/^[A-Za-z0-9]/, fragment) do
          fragment
        else
          "path:#{fragment}"
        end
    end
  end

  defp stable_id_fragment(value), do: encode_value(value)

  def provider_counteroffer_duration_delta(row) do
    with start when is_number(start) <- numeric_or_nil(row["starts_at_s"]),
         finish when is_number(finish) <- numeric_or_nil(row["ends_at_s"]),
         counter_start when is_number(counter_start) <-
           numeric_or_nil(row["provider_counteroffer_starts_at_s"]),
         counter_finish when is_number(counter_finish) <-
           numeric_or_nil(row["provider_counteroffer_ends_at_s"]) do
      counter_finish - counter_start - (finish - start)
    else
      _value -> nil
    end
  end

  def numeric_delta(left, right) do
    with left when is_number(left) <- numeric_or_nil(left),
         right when is_number(right) <- numeric_or_nil(right) do
      left - right
    else
      _value -> nil
    end
  end

  defp numeric_or_nil(value) when is_integer(value) or is_float(value), do: value * 1.0

  defp numeric_or_nil(value) when is_binary(value) do
    case Float.parse(String.trim(value)) do
      {number, ""} -> number
      _other -> nil
    end
  end

  defp numeric_or_nil(_value), do: nil

  defp positive_report_count?(summary, field) do
    case numeric_or_nil(summary[field]) do
      nil -> false
      value -> value > 0
    end
  end
end
