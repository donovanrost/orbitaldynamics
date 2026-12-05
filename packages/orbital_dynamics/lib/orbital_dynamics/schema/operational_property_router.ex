defmodule OrbitalDynamics.Schema.OperationalPropertyRouter do
  @moduledoc false

  alias OrbitalDynamics.Contracts.OperationalReadinessCapabilityContext

  import OrbitalDynamics.Schema.JsonSchemaPropertySupport,
    only: [context_value: 2, fallback: 4, provider: 3]

  def property(field, contract_name, contract, context)
      when contract_name in ["quality_gate_report.v1"] do
    OrbitalDynamics.Schema.QualityGateReportPropertyDispatch.property(
      field,
      contract_name,
      contract,
      capability: fn -> provider(context, :operational_readiness_capabilities, []) end,
      operational_summary_model_limits:
        &OperationalReadinessCapabilityContext.quality_gate_summary_model_limits/0,
      report_model_limits:
        &OperationalReadinessCapabilityContext.quality_gate_report_model_limits/0,
      row_schema: fn -> provider(context, :quality_gate_report_row_json_schema, []) end,
      stable_id_pattern: context_value(context, :stable_id_pattern),
      default_property: fn arg1, arg2, arg3 -> fallback(arg1, arg2, arg3, context) end
    )
  end
end
