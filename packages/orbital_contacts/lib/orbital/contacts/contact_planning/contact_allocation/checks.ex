defmodule Orbital.Contacts.ContactPlanning.ContactAllocation.Checks do
  @moduledoc false

  import Orbital.Artifact.PrimitiveValidation, only: [error: 2]

  # Artifacts are spec-backed: embedded validation goes through the catalogue.
  def validate_artifact(issues, path, artifact, contract_name),
    do: Orbital.Artifact.Catalog.validate_embedded(issues, path, contract_name, artifact)

  @doc "Cross-field checks of the spec `semantic_checks/2` callbacks (derived checks already ran)."
  def semantics(issues, path, artifact, contract_name),
    do: validate_registered_artifact(issues, path, artifact, contract_name)

  def validate_report_artifact(issues, path, artifact),
    do: validate_artifact(issues, path, artifact, "contact_allocation_report.v2")

  def validate_summary_artifact(issues, path, artifact),
    do: validate_artifact(issues, path, artifact, "contact_allocation_summary.v2")

  def validate_reservation_conflict_artifact(issues, path, artifact),
    do:
      validate_artifact(
        issues,
        path,
        artifact,
        "contact_allocation_reservation_conflict_summary.v2"
      )

  def validate_station_pressure_artifact(issues, path, artifact),
    do:
      validate_artifact(
        issues,
        path,
        artifact,
        "contact_allocation_station_pressure_summary.v2"
      )

  def validate_capacity_pack_artifact(issues, path, artifact),
    do: validate_artifact(issues, path, artifact, "contact_allocation_capacity_pack_summary.v2")

  def validate_provider_reservation_request_artifact(issues, path, artifact),
    do:
      validate_artifact(
        issues,
        path,
        artifact,
        "contact_allocation_provider_reservation_request_summary.v2"
      )

  def validate_optional_summary(issues, _path, nil), do: issues

  def validate_optional_summary(issues, path, %{} = summary),
    do: validate_summary_artifact(issues, path, summary)

  def validate_optional_summary(issues, path, _summary),
    do: [error(path, "must be an object") | issues]

  def validate_optional_summaries(issues, _path, nil), do: issues

  def validate_optional_summaries(issues, path, summaries) when is_list(summaries) do
    summaries
    |> Enum.with_index()
    |> Enum.reduce(issues, fn
      {%{} = summary, index}, acc ->
        validate_summary_artifact(acc, "#{path}[#{index}]", summary)

      {_summary, index}, acc ->
        [error("#{path}[#{index}]", "must be an object") | acc]
    end)
  end

  def validate_optional_summaries(issues, path, _summaries),
    do: [error(path, "must be a list") | issues]

  def validate_optional_station_pressure_summary(issues, _path, nil), do: issues

  def validate_optional_station_pressure_summary(issues, path, %{} = summary),
    do: validate_station_pressure_artifact(issues, path, summary)

  def validate_optional_station_pressure_summary(issues, path, _summary),
    do: [error(path, "must be an object") | issues]

  def validate_optional_station_pressure_summaries(issues, _path, nil), do: issues

  def validate_optional_station_pressure_summaries(issues, path, summaries)
      when is_list(summaries) do
    summaries
    |> Enum.with_index()
    |> Enum.reduce(issues, fn
      {%{} = summary, index}, acc ->
        validate_station_pressure_artifact(acc, "#{path}[#{index}]", summary)

      {_summary, index}, acc ->
        [error("#{path}[#{index}]", "must be an object") | acc]
    end)
  end

  def validate_optional_station_pressure_summaries(issues, path, _summaries),
    do: [error(path, "must be a list") | issues]

  def validate_optional_reservation_conflict_summary(issues, _path, nil), do: issues

  def validate_optional_reservation_conflict_summary(issues, path, %{} = summary),
    do: validate_reservation_conflict_artifact(issues, path, summary)

  def validate_optional_reservation_conflict_summary(issues, path, _summary),
    do: [error(path, "must be an object") | issues]

  def validate_optional_reservation_conflict_summaries(issues, _path, nil), do: issues

  def validate_optional_reservation_conflict_summaries(issues, path, summaries)
      when is_list(summaries) do
    summaries
    |> Enum.with_index()
    |> Enum.reduce(issues, fn
      {%{} = summary, index}, acc ->
        validate_reservation_conflict_artifact(acc, "#{path}[#{index}]", summary)

      {_summary, index}, acc ->
        [error("#{path}[#{index}]", "must be an object") | acc]
    end)
  end

  def validate_optional_reservation_conflict_summaries(issues, path, _summaries),
    do: [error(path, "must be a list") | issues]

  def validate_optional_capacity_pack_summary(issues, _path, nil), do: issues

  def validate_optional_capacity_pack_summary(issues, path, %{} = summary),
    do: validate_capacity_pack_artifact(issues, path, summary)

  def validate_optional_capacity_pack_summary(issues, path, _summary),
    do: [error(path, "must be an object") | issues]

  def validate_optional_capacity_pack_summaries(issues, _path, nil), do: issues

  def validate_optional_capacity_pack_summaries(issues, path, summaries)
      when is_list(summaries) do
    summaries
    |> Enum.with_index()
    |> Enum.reduce(issues, fn
      {%{} = summary, index}, acc ->
        validate_capacity_pack_artifact(acc, "#{path}[#{index}]", summary)

      {_summary, index}, acc ->
        [error("#{path}[#{index}]", "must be an object") | acc]
    end)
  end

  def validate_optional_capacity_pack_summaries(issues, path, _summaries),
    do: [error(path, "must be a list") | issues]

  def validate_optional_provider_reservation_request_summary(issues, _path, nil), do: issues

  def validate_optional_provider_reservation_request_summary(issues, path, %{} = summary),
    do: validate_provider_reservation_request_artifact(issues, path, summary)

  def validate_optional_provider_reservation_request_summary(issues, path, _summary),
    do: [error(path, "must be an object") | issues]

  def validate_optional_provider_reservation_request_summaries(issues, _path, nil), do: issues

  def validate_optional_provider_reservation_request_summaries(issues, path, summaries)
      when is_list(summaries) do
    summaries
    |> Enum.with_index()
    |> Enum.reduce(issues, fn
      {%{} = summary, index}, acc ->
        validate_provider_reservation_request_artifact(acc, "#{path}[#{index}]", summary)

      {_summary, index}, acc ->
        [error("#{path}[#{index}]", "must be an object") | acc]
    end)
  end

  def validate_optional_provider_reservation_request_summaries(issues, path, _summaries),
    do: [error(path, "must be a list") | issues]

  def validate_optional_report(issues, report),
    do: validate_optional_report_at(issues, "$.contact_allocation_report", report)

  def validate_optional_report_at(issues, _path, nil), do: issues

  # Embedded entry point (BUG-INT-3): the embedding artifact's spec derives its own required
  # fields, so the report is checked by the hand validator only, as before the spec existed;
  # going through the catalogue would demand the standalone-required fields.
  def validate_optional_report_at(issues, path, %{} = report),
    do: validate_report(issues, path, report)

  def validate_optional_report_at(issues, path, _report),
    do: [error(path, "must be an object") | issues]

  def validate_report(issues, path, report),
    do: validate_report(issues, path, report, default_callbacks())

  def validate_report(issues, path, report, callbacks) do
    Orbital.Contacts.Contracts.ContactAllocationReportContracts.validate_report(
      issues,
      path,
      report,
      model_limits(),
      callbacks
    )
  end

  def validate_row(issues, path, row),
    do: validate_row(issues, path, row, default_callbacks())

  def validate_row(issues, path, row, callbacks),
    do:
      Orbital.Contacts.Contracts.ContactAllocationReportContracts.validate_row(
        issues,
        path,
        row,
        callbacks
      )

  def validate_capacity_pack_group(issues, path, group),
    do: validate_capacity_pack_group(issues, path, group, default_callbacks())

  def validate_capacity_pack_group(issues, path, group, callbacks),
    do:
      Orbital.Contacts.Contracts.ContactAllocationReportContracts.validate_capacity_pack_group(
        issues,
        path,
        group,
        callbacks
      )

  def validate_counts(issues, path, report),
    do: validate_counts(issues, path, report, default_callbacks())

  def validate_counts(issues, path, report, callbacks),
    do:
      Orbital.Contacts.Contracts.ContactAllocationReportContracts.validate_counts(
        issues,
        path,
        report,
        callbacks
      )

  def validate_summary(issues, path, summary),
    do: validate_summary(issues, path, summary, default_callbacks())

  def validate_summary(issues, path, summary, callbacks) do
    Orbital.Contacts.Contracts.ContactAllocationSummaryContracts.validate_summary(
      issues,
      path,
      summary,
      row_callback(callbacks),
      group_callback(callbacks)
    )
  end

  def validate_reservation_conflict_summary(issues, path, summary),
    do: validate_reservation_conflict_summary(issues, path, summary, default_callbacks())

  def validate_reservation_conflict_summary(issues, path, summary, callbacks),
    do:
      Orbital.Contacts.Contracts.ContactAllocationReservationConflictSummaryContracts.validate_summary(
        issues,
        path,
        summary,
        row_callback(callbacks)
      )

  def validate_station_pressure_summary(issues, path, summary),
    do: validate_station_pressure_summary(issues, path, summary, default_callbacks())

  def validate_station_pressure_summary(issues, path, summary, callbacks),
    do:
      Orbital.Contacts.Contracts.ContactAllocationStationPressureSummaryContracts.validate_summary(
        issues,
        path,
        summary,
        row_callback(callbacks)
      )

  def validate_capacity_pack_summary(issues, path, summary),
    do: validate_capacity_pack_summary(issues, path, summary, default_callbacks())

  def validate_capacity_pack_summary(issues, path, summary, callbacks) do
    Orbital.Contacts.Contracts.ContactAllocationCapacityPackSummaryContracts.validate_summary(
      issues,
      path,
      summary,
      row_callback(callbacks),
      group_callback(callbacks)
    )
  end

  def validate_provider_reservation_request_summary(issues, path, summary),
    do:
      validate_provider_reservation_request_summary(
        issues,
        path,
        summary,
        default_callbacks()
      )

  def validate_provider_reservation_request_summary(issues, path, summary, callbacks),
    do:
      Orbital.Contacts.Contracts.ContactAllocationProviderReservationRequestSummaryContracts.validate_summary(
        issues,
        path,
        summary,
        row_callback(callbacks)
      )

  def validate_duplicate_evidence(issues, path, row),
    do: validate_duplicate_evidence(issues, path, row, default_callbacks())

  def validate_duplicate_evidence(issues, path, row, callbacks),
    do:
      Orbital.Contacts.Contracts.ContactAllocationReportContracts.validate_duplicate_evidence(
        issues,
        path,
        row,
        callbacks
      )

  defp validate_registered_artifact(issues, path, artifact, "contact_allocation_report.v2"),
    do: validate_report(issues, path, artifact)

  defp validate_registered_artifact(issues, path, artifact, "contact_allocation_summary.v2"),
    do: validate_summary(issues, path, artifact)

  defp validate_registered_artifact(
         issues,
         path,
         artifact,
         "contact_allocation_reservation_conflict_summary.v2"
       ),
       do: validate_reservation_conflict_summary(issues, path, artifact)

  defp validate_registered_artifact(
         issues,
         path,
         artifact,
         "contact_allocation_station_pressure_summary.v2"
       ),
       do: validate_station_pressure_summary(issues, path, artifact)

  defp validate_registered_artifact(
         issues,
         path,
         artifact,
         "contact_allocation_capacity_pack_summary.v2"
       ),
       do: validate_capacity_pack_summary(issues, path, artifact)

  defp validate_registered_artifact(
         issues,
         path,
         artifact,
         "contact_allocation_provider_reservation_request_summary.v2"
       ),
       do: validate_provider_reservation_request_summary(issues, path, artifact)

  defp default_callbacks do
    [
      validate_optional_station_calendar_report:
        &Orbital.Contacts.GroundNetwork.StationCalendar.Checks.validate_optional_calendar_report/2,
      validate_optional_contact_filter_report:
        &Orbital.Contacts.ContactPlanning.ContactContention.Checks.validate_optional_filter_report/2,
      validate_optional_contact_contention_report:
        &Orbital.Contacts.ContactPlanning.ContactContention.Checks.validate_optional_contention_report/2,
      validate_optional_contact_contention_resolution_report:
        &Orbital.Contacts.ContactPlanning.ContactContention.Checks.validate_optional_contention_resolution_report/2,
      validate_contact_allocation_report_counts: &validate_counts/3,
      validate_contact_allocation_row: &validate_row/3,
      validate_contact_allocation_capacity_pack_group: &validate_capacity_pack_group/3,
      validate_optional_actual_data_rate_throughput_derivation:
        &Orbital.Activity.Contracts.ExecutionMetricContracts.validate_optional_actual_data_rate_throughput_derivation/4,
      validate_contact_contention_deferred_priority:
        &Orbital.Contacts.Contracts.ContactContentionReportContracts.validate_deferred_priority/3,
      validate_priority_field_evidence_counts:
        &Orbital.Contacts.Contracts.PriorityOverrideContracts.validate_field_evidence_counts/3,
      validate_override_count_matches_ids:
        &Orbital.Contacts.Contracts.PriorityOverrideContracts.validate_count_matches_ids/5,
      validate_station_calendar_contact_counts:
        &Orbital.Contacts.Contracts.StationCalendarContactCountContracts.validate/3
    ]
  end

  defp row_callback(callbacks),
    do: fn issues, path, row -> validate_row(issues, path, row, callbacks) end

  defp group_callback(callbacks),
    do: fn issues, path, group -> validate_capacity_pack_group(issues, path, group, callbacks) end

  defp model_limits do
    Orbital.Contacts.ContactPlanning.ContactAllocation.capabilities()
    |> Map.fetch!(:known_limits)
    |> Enum.map(&Atom.to_string/1)
  end
end
