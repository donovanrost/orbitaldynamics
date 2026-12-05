defmodule OrbitalDynamics.Contracts.StationReservationValidation do
  @moduledoc false

  import Orbital.Artifact.PrimitiveValidation, only: [error: 2]

  @report_models [
    "artifact_only_station_reservation_summary",
    "preserved_station_reservation_hold_summary",
    "preserved_station_reservation_hold_import_readiness_summary"
  ]

  # Artifacts are spec-backed: embedded validation goes through the catalogue.
  def validate_artifact(issues, path, artifact, contract_name),
    do: Orbital.Artifact.Catalog.validate_embedded(issues, path, contract_name, artifact)

  @doc "Cross-field checks of the spec `semantic_checks/2` callbacks (derived checks already ran)."
  def semantics(issues, path, artifact, contract_name),
    do: validate_registered_artifact(issues, path, artifact, contract_name)

  def validate_report_artifact(issues, path, artifact),
    do: validate_artifact(issues, path, artifact, "station_reservation_report.v1")

  def validate_optional_report(issues, _path, nil), do: issues

  def validate_optional_report(issues, path, %{} = report),
    do: validate_report_artifact(issues, path, report)

  def validate_optional_report(issues, path, _report),
    do: [error(path, "must be an object") | issues]

  def validate_review_artifact(issues, path, artifact),
    do: validate_artifact(issues, path, artifact, "station_reservation_review_summary.v1")

  def validate_hold_artifact(issues, path, artifact),
    do: validate_artifact(issues, path, artifact, "station_reservation_hold_summary.v1")

  def validate_hold_import_artifact(issues, path, artifact),
    do:
      validate_artifact(
        issues,
        path,
        artifact,
        "station_reservation_hold_import_readiness_summary.v1"
      )

  def validate_calendar_provider_artifact(issues, path, artifact),
    do: validate_artifact(issues, path, artifact, "station_calendar_provider.v1")

  def validate_optional_calendar_provider(issues, _path, nil), do: issues

  def validate_optional_calendar_provider(issues, path, %{} = provider),
    do: validate_calendar_provider_artifact(issues, path, provider)

  def validate_optional_calendar_provider(issues, path, _provider),
    do: [error(path, "must be an object") | issues]

  def validate_calendar_report_artifact(issues, path, artifact),
    do: validate_artifact(issues, path, artifact, "station_calendar_report.v1")

  def validate_calendar_precedence_artifact(issues, path, artifact),
    do: validate_artifact(issues, path, artifact, "station_calendar_precedence_summary.v1")

  def validate_optional_calendar_precedence_summary(issues, _path, nil), do: issues

  def validate_optional_calendar_precedence_summary(issues, path, %{} = summary),
    do: validate_calendar_precedence_artifact(issues, path, summary)

  def validate_optional_calendar_precedence_summary(issues, path, _summary),
    do: [error(path, "must be an object") | issues]

  def validate_optional_calendar_report(issues, report),
    do: validate_optional_calendar_report(issues, "$.station_calendar_report", report)

  def validate_optional_calendar_report(issues, _path, nil), do: issues

  def validate_optional_calendar_report(issues, path, %{} = report),
    do: validate_calendar_report_artifact(issues, path, report)

  def validate_optional_calendar_report(issues, path, _report),
    do: [error(path, "must be an object") | issues]

  defp calendar_report_semantics(issues, path, report) do
    OrbitalDynamics.Contracts.StationCalendarReportContracts.validate_optional_report(
      issues,
      path,
      report,
      model(),
      model_limits()
    )
  end

  def validate_review_summary(issues, path, summary) do
    OrbitalDynamics.Contracts.StationReservationSummaryContracts.validate_review(
      issues,
      path,
      summary,
      model_limits()
    )
  end

  def validate_optional_review_summary(issues, _path, nil), do: issues

  def validate_optional_review_summary(issues, path, %{} = summary),
    do: validate_review_artifact(issues, path, summary)

  def validate_optional_review_summary(issues, path, _summary),
    do: [error(path, "must be an object") | issues]

  def validate_hold_summary(issues, path, summary) do
    OrbitalDynamics.Contracts.StationReservationSummaryContracts.validate_hold(
      issues,
      path,
      summary,
      model_limits()
    )
  end

  def validate_optional_hold_summary(issues, _path, nil), do: issues

  def validate_optional_hold_summary(issues, path, %{} = summary),
    do: validate_hold_artifact(issues, path, summary)

  def validate_optional_hold_summary(issues, path, _summary),
    do: [error(path, "must be an object") | issues]

  def validate_hold_import_readiness_summary(issues, path, summary) do
    OrbitalDynamics.Contracts.StationReservationSummaryContracts.validate_hold_import_readiness(
      issues,
      path,
      summary,
      model_limits()
    )
  end

  def validate_optional_hold_import_readiness_summary(issues, _path, nil), do: issues

  def validate_optional_hold_import_readiness_summary(issues, path, %{} = summary),
    do: validate_hold_import_artifact(issues, path, summary)

  def validate_optional_hold_import_readiness_summary(issues, path, _summary),
    do: [error(path, "must be an object") | issues]

  defp validate_registered_artifact(issues, path, artifact, "station_reservation_report.v1") do
    OrbitalDynamics.Contracts.StationReservationReportContracts.validate(
      issues,
      path,
      artifact,
      @report_models
    )
  end

  defp validate_registered_artifact(
         issues,
         path,
         artifact,
         "station_reservation_review_summary.v1"
       ),
       do: validate_review_summary(issues, path, artifact)

  defp validate_registered_artifact(
         issues,
         path,
         artifact,
         "station_reservation_hold_summary.v1"
       ),
       do: validate_hold_summary(issues, path, artifact)

  defp validate_registered_artifact(
         issues,
         path,
         artifact,
         "station_reservation_hold_import_readiness_summary.v1"
       ),
       do: validate_hold_import_readiness_summary(issues, path, artifact)

  defp validate_registered_artifact(issues, path, artifact, "station_calendar_provider.v1"),
    do:
      OrbitalDynamics.Contracts.StationCalendarProviderContracts.validate(issues, path, artifact)

  defp validate_registered_artifact(issues, path, artifact, "station_calendar_report.v1"),
    do: calendar_report_semantics(issues, path, artifact)

  defp validate_registered_artifact(
         issues,
         path,
         artifact,
         "station_calendar_precedence_summary.v1"
       ) do
    OrbitalDynamics.Contracts.StationCalendarPrecedenceSummaryContracts.validate(
      issues,
      path,
      artifact,
      model_limits()
    )
  end

  defp model_limits do
    OrbitalDynamics.Contracts.StationCalendarCapabilityContext.station_calendar_report_model_limits()
  end

  defp model do
    OrbitalDynamics.Contracts.StationCalendarCapabilityContext.station_calendar_report_model()
  end
end
