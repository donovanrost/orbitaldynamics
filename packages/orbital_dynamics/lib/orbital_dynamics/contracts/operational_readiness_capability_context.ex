defmodule OrbitalDynamics.Contracts.OperationalReadinessCapabilityContext do
  @moduledoc false

  def operational_readiness_capabilities do
    OrbitalDynamics.OperationalReadiness.capabilities()
  end

  def operational_readiness_model_limits do
    operational_readiness_capabilities()
    |> Map.fetch!(:known_limits)
    |> Enum.map(&Atom.to_string/1)
  end

  def operational_readiness_gate_summary_model_limits do
    [
      "operational_readiness_gate_summary_routes_only",
      "operational_readiness_gate_summary_does_not_approve_or_import"
    ]
  end

  def operational_execution_boundary_summary_model_limits do
    [
      "operational_execution_boundary_summary_routes_only",
      "operational_execution_boundary_summary_does_not_execute_or_import"
    ]
  end

  def operational_import_eligibility_summary_model_limits do
    [
      "operational_import_eligibility_summary_routes_only",
      "operational_import_eligibility_summary_does_not_approve_or_import"
    ]
  end

  def quality_gate_report_model_limits do
    [
      "quality_gate_report_derives_classification_from_gate_rows",
      "quality_gate_report_does_not_approve_or_import"
    ]
  end

  def quality_gate_summary_model_limits do
    [
      "quality_gate_summary_derives_classification_from_gate_rows",
      "quality_gate_summary_does_not_approve_or_import"
    ]
  end

  def quality_gate_unavailable_resource_summary_model_limits do
    [
      "quality_gate_unavailable_resource_summary_routes_only",
      "quality_gate_unavailable_resource_summary_does_not_approve_or_import"
    ]
  end

  def quality_gate_operator_training_summary_model_limits do
    [
      "quality_gate_operator_training_summary_routes_only",
      "quality_gate_operator_training_summary_does_not_approve_or_import"
    ]
  end

  def quality_gate_schema_validation_summary_model_limits do
    [
      "quality_gate_schema_validation_summary_routes_only",
      "quality_gate_schema_validation_summary_does_not_approve_or_import"
    ]
  end

  def quality_gate_import_readiness_summary_model_limits do
    [
      "quality_gate_import_readiness_summary_routes_only",
      "quality_gate_import_readiness_summary_does_not_approve_or_import"
    ]
  end
end
