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

  def validate_report(issues, path, report) do
    Orbital.Contacts.Contracts.ContactAllocationReportContracts.validate_report(
      issues,
      path,
      report,
      model_limits()
    )
  end

  def validate_row(issues, path, row),
    do:
      Orbital.Contacts.Contracts.ContactAllocationReportContracts.validate_row(
        issues,
        path,
        row
      )

  def validate_capacity_pack_group(issues, path, group),
    do:
      Orbital.Contacts.Contracts.ContactAllocationReportContracts.validate_capacity_pack_group(
        issues,
        path,
        group
      )

  def validate_counts(issues, path, report),
    do:
      Orbital.Contacts.Contracts.ContactAllocationReportContracts.validate_counts(
        issues,
        path,
        report
      )

  def validate_summary(issues, path, summary) do
    Orbital.Contacts.Contracts.ContactAllocationSummaryContracts.validate_summary(
      issues,
      path,
      summary,
      &validate_row/3,
      &validate_capacity_pack_group/3
    )
  end

  def validate_reservation_conflict_summary(issues, path, summary),
    do:
      Orbital.Contacts.Contracts.ContactAllocationReservationConflictSummaryContracts.validate_summary(
        issues,
        path,
        summary,
        &validate_row/3
      )

  def validate_station_pressure_summary(issues, path, summary),
    do:
      Orbital.Contacts.Contracts.ContactAllocationStationPressureSummaryContracts.validate_summary(
        issues,
        path,
        summary,
        &validate_row/3
      )

  def validate_capacity_pack_summary(issues, path, summary) do
    Orbital.Contacts.Contracts.ContactAllocationCapacityPackSummaryContracts.validate_summary(
      issues,
      path,
      summary,
      &validate_row/3,
      &validate_capacity_pack_group/3
    )
  end

  def validate_provider_reservation_request_summary(issues, path, summary),
    do:
      Orbital.Contacts.Contracts.ContactAllocationProviderReservationRequestSummaryContracts.validate_summary(
        issues,
        path,
        summary,
        &validate_row/3
      )

  def validate_duplicate_evidence(issues, path, row),
    do:
      Orbital.Contacts.Contracts.ContactAllocationReportContracts.validate_duplicate_evidence(
        issues,
        path,
        row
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

  defp model_limits do
    Orbital.Contacts.ContactPlanning.ContactAllocation.capabilities()
    |> Map.fetch!(:known_limits)
    |> Enum.map(&Atom.to_string/1)
  end
end
