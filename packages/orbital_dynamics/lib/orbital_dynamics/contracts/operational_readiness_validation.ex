defmodule OrbitalDynamics.Contracts.OperationalReadinessValidation do
  @moduledoc false

  import Orbital.Artifact.PrimitiveValidation, only: [error: 2, require_fields: 4]

  def validate_artifact(issues, path, artifact, contract_name) do
    issues
    |> require_fields(path, artifact, required_fields(contract_name))
    |> validate_artifact_contract(path, artifact, contract_name)
  end

  def validate_optional_operational_readiness_report(issues, _path, nil), do: issues

  def validate_optional_operational_readiness_report(issues, path, %{} = report),
    do: validate_operational_readiness_report(issues, path, report)

  def validate_optional_operational_readiness_report(issues, path, _report),
    do: [error(path, "must be an object") | issues]

  def validate_optional_operational_import_eligibility_summary(issues, _path, nil),
    do: issues

  def validate_optional_operational_import_eligibility_summary(issues, path, %{} = summary),
    do: validate_operational_import_eligibility_summary(issues, path, summary)

  def validate_optional_operational_import_eligibility_summary(issues, path, _summary),
    do: [error(path, "must be an object") | issues]

  def validate_optional_operational_readiness_gate_summary(issues, _path, nil), do: issues

  def validate_optional_operational_readiness_gate_summary(issues, path, %{} = summary),
    do: validate_operational_readiness_gate_summary(issues, path, summary)

  def validate_optional_operational_readiness_gate_summary(issues, path, _summary),
    do: [error(path, "must be an object") | issues]

  def validate_optional_operational_execution_boundary_summary(issues, _path, nil),
    do: issues

  def validate_optional_operational_execution_boundary_summary(issues, path, %{} = summary),
    do: validate_operational_execution_boundary_summary(issues, path, summary)

  def validate_optional_operational_execution_boundary_summary(issues, path, _summary),
    do: [error(path, "must be an object") | issues]

  def validate_optional_operational_quality_gate_summary(issues, _path, nil), do: issues

  def validate_optional_operational_quality_gate_summary(issues, path, %{} = summary),
    do: validate_operational_quality_gate_summary(issues, path, summary)

  def validate_optional_operational_quality_gate_summary(issues, path, _summary),
    do: [error(path, "must be an object") | issues]

  def validate_optional_operational_quality_gate_unavailable_resource_summary(
        issues,
        _path,
        nil
      ),
      do: issues

  def validate_optional_operational_quality_gate_unavailable_resource_summary(
        issues,
        path,
        %{} = summary
      ),
      do: validate_operational_quality_gate_unavailable_resource_summary(issues, path, summary)

  def validate_optional_operational_quality_gate_unavailable_resource_summary(
        issues,
        path,
        _summary
      ),
      do: [error(path, "must be an object") | issues]

  def validate_optional_operational_quality_gate_operator_training_summary(issues, _path, nil),
    do: issues

  def validate_optional_operational_quality_gate_operator_training_summary(
        issues,
        path,
        %{} = summary
      ),
      do: validate_operational_quality_gate_operator_training_summary(issues, path, summary)

  def validate_optional_operational_quality_gate_operator_training_summary(
        issues,
        path,
        _summary
      ),
      do: [error(path, "must be an object") | issues]

  def validate_optional_operational_quality_gate_schema_validation_summary(issues, _path, nil),
    do: issues

  def validate_optional_operational_quality_gate_schema_validation_summary(
        issues,
        path,
        %{} = summary
      ),
      do: validate_operational_quality_gate_schema_validation_summary(issues, path, summary)

  def validate_optional_operational_quality_gate_schema_validation_summary(
        issues,
        path,
        _summary
      ),
      do: [error(path, "must be an object") | issues]

  def validate_optional_operational_quality_gate_import_readiness_summary(issues, _path, nil),
    do: issues

  def validate_optional_operational_quality_gate_import_readiness_summary(
        issues,
        path,
        %{} = summary
      ),
      do: validate_operational_quality_gate_import_readiness_summary(issues, path, summary)

  def validate_optional_operational_quality_gate_import_readiness_summary(
        issues,
        path,
        _summary
      ),
      do: [error(path, "must be an object") | issues]

  def validate_optional_quality_gate_report(issues, _path, nil), do: issues

  def validate_optional_quality_gate_report(issues, path, %{} = report),
    do: validate_quality_gate_report(issues, path, report)

  def validate_optional_quality_gate_report(issues, path, _report),
    do: [error(path, "must be an object") | issues]

  def validate_operational_readiness_report(issues, path, report) do
    OrbitalDynamics.Contracts.OperationalReadinessReportContracts.validate(
      issues,
      path,
      report,
      OrbitalDynamics.Contracts.OperationalReadinessCapabilityContext.operational_readiness_model_limits(),
      &validate_operational_readiness_gate/3,
      &validate_operational_readiness_evidence/3
    )
  end

  def validate_operational_import_eligibility_summary(issues, path, summary) do
    OrbitalDynamics.Contracts.OperationalImportEligibilitySummaryContracts.validate_summary(
      issues,
      path,
      summary,
      OrbitalDynamics.Contracts.OperationalReadinessCapabilityContext.operational_import_eligibility_summary_model_limits(),
      &validate_operational_readiness_gate/3
    )
  end

  def validate_operational_readiness_gate_summary(issues, path, summary) do
    OrbitalDynamics.Contracts.OperationalReadinessGateSummaryContracts.validate_summary(
      issues,
      path,
      summary,
      OrbitalDynamics.Contracts.OperationalReadinessCapabilityContext.operational_readiness_gate_summary_model_limits(),
      &validate_operational_readiness_gate/3
    )
  end

  def validate_operational_execution_boundary_summary(issues, path, summary) do
    OrbitalDynamics.Contracts.OperationalExecutionBoundarySummaryContracts.validate_summary(
      issues,
      path,
      summary,
      OrbitalDynamics.Contracts.OperationalReadinessCapabilityContext.operational_execution_boundary_summary_model_limits(),
      &validate_operational_readiness_gate/3
    )
  end

  def validate_operational_readiness_gate(issues, path, gate) do
    OrbitalDynamics.Contracts.OperationalReadinessGateContracts.validate(
      issues,
      path,
      gate,
      &OrbitalDynamics.Contracts.CandidateRefreshReportContracts.validate_timeline_publication_context/3
    )
  end

  def validate_operational_readiness_evidence(issues, path, evidence) do
    OrbitalDynamics.Contracts.OperationalReadinessEvidenceContracts.validate(
      issues,
      path,
      evidence,
      &validate_operational_readiness_resource_context/3,
      &OrbitalDynamics.Contracts.CandidateRefreshReportContracts.validate_timeline_publication_context/3
    )
  end

  def validate_operational_quality_gate_summary(issues, path, summary) do
    OrbitalDynamics.Contracts.OperationalQualityGateSummaryContracts.validate_summary(
      issues,
      path,
      summary,
      OrbitalDynamics.Contracts.OperationalReadinessCapabilityContext.quality_gate_summary_model_limits(),
      &validate_quality_gate_row/3
    )
  end

  def validate_operational_quality_gate_unavailable_resource_summary(issues, path, summary) do
    OrbitalDynamics.Contracts.OperationalQualityGateUnavailableResourceSummaryContracts.validate_summary(
      issues,
      path,
      summary,
      OrbitalDynamics.Contracts.OperationalReadinessCapabilityContext.quality_gate_unavailable_resource_summary_model_limits()
    )
  end

  def validate_operational_quality_gate_operator_training_summary(issues, path, summary) do
    OrbitalDynamics.Contracts.OperationalQualityGateOperatorTrainingSummaryContracts.validate_summary(
      issues,
      path,
      summary,
      OrbitalDynamics.Contracts.OperationalReadinessCapabilityContext.quality_gate_operator_training_summary_model_limits()
    )
  end

  def validate_operational_quality_gate_schema_validation_summary(issues, path, summary) do
    OrbitalDynamics.Contracts.OperationalQualityGateSchemaValidationSummaryContracts.validate_summary(
      issues,
      path,
      summary,
      OrbitalDynamics.Contracts.OperationalReadinessCapabilityContext.quality_gate_schema_validation_summary_model_limits()
    )
  end

  def validate_operational_quality_gate_import_readiness_summary(issues, path, summary) do
    OrbitalDynamics.Contracts.OperationalQualityGateImportReadinessSummaryContracts.validate_summary(
      issues,
      path,
      summary,
      OrbitalDynamics.Contracts.OperationalReadinessCapabilityContext.quality_gate_import_readiness_summary_model_limits(),
      &OrbitalDynamics.Contracts.CandidateRefreshReportContracts.validate_timeline_publication_context/3
    )
  end

  def validate_quality_gate_report(issues, path, report) do
    OrbitalDynamics.Contracts.QualityGateReportContracts.validate_report(
      issues,
      path,
      report,
      OrbitalDynamics.Contracts.OperationalReadinessCapabilityContext.quality_gate_report_model_limits(),
      &validate_quality_gate_row/3
    )
  end

  def validate_quality_gate_row(issues, path, row) do
    OrbitalDynamics.Contracts.QualityGateRowContracts.validate(
      issues,
      path,
      row,
      &OrbitalDynamics.Contracts.OperationalReadinessHandoffContracts.validate_gate_matches_source/3,
      &OrbitalDynamics.Contracts.OperationalReadinessHandoffContracts.validate_report_matches_source/3,
      &OrbitalDynamics.Contracts.CandidateRefreshReportContracts.validate_timeline_publication_context/3
    )
  end

  def validate_operational_readiness_resource_context(issues, path, row) do
    OrbitalDynamics.Contracts.OperationalReadinessContextContracts.validate_resource_context(
      issues,
      path,
      row
    )
  end

  def validate_operational_readiness_cadence_import_context(issues, path, row) do
    OrbitalDynamics.Contracts.OperationalReadinessContextContracts.validate_cadence_import_context(
      issues,
      path,
      row
    )
  end

  defp validate_artifact_contract(issues, path, artifact, "operational_readiness_report.v1"),
    do: validate_operational_readiness_report(issues, path, artifact)

  defp validate_artifact_contract(
         issues,
         path,
         artifact,
         "operational_import_eligibility_summary.v1"
       ),
       do: validate_operational_import_eligibility_summary(issues, path, artifact)

  defp validate_artifact_contract(
         issues,
         path,
         artifact,
         "operational_readiness_gate_summary.v1"
       ),
       do: validate_operational_readiness_gate_summary(issues, path, artifact)

  defp validate_artifact_contract(
         issues,
         path,
         artifact,
         "operational_execution_boundary_summary.v1"
       ),
       do: validate_operational_execution_boundary_summary(issues, path, artifact)

  defp validate_artifact_contract(
         issues,
         path,
         artifact,
         "operational_quality_gate_summary.v1"
       ),
       do: validate_operational_quality_gate_summary(issues, path, artifact)

  defp validate_artifact_contract(
         issues,
         path,
         artifact,
         "operational_quality_gate_unavailable_resource_summary.v1"
       ),
       do: validate_operational_quality_gate_unavailable_resource_summary(issues, path, artifact)

  defp validate_artifact_contract(
         issues,
         path,
         artifact,
         "operational_quality_gate_operator_training_summary.v1"
       ),
       do: validate_operational_quality_gate_operator_training_summary(issues, path, artifact)

  defp validate_artifact_contract(
         issues,
         path,
         artifact,
         "operational_quality_gate_schema_validation_summary.v1"
       ),
       do: validate_operational_quality_gate_schema_validation_summary(issues, path, artifact)

  defp validate_artifact_contract(
         issues,
         path,
         artifact,
         "operational_quality_gate_import_readiness_summary.v1"
       ),
       do: validate_operational_quality_gate_import_readiness_summary(issues, path, artifact)

  defp validate_artifact_contract(issues, path, artifact, "quality_gate_report.v1"),
    do: validate_quality_gate_report(issues, path, artifact)

  defp required_fields(contract_name) do
    {:ok, _module, contract} = Orbital.Artifact.Catalog.fetch(contract_name)
    Map.fetch!(contract, "required_fields")
  end
end
