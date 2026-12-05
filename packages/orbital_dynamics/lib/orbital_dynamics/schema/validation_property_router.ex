defmodule OrbitalDynamics.Schema.ValidationPropertyRouter do
  @moduledoc false

  import OrbitalDynamics.Schema.JsonSchemaPropertySupport,
    only: [context_value: 2, fallback: 4, provider: 3]

  def property(field, contract_name, contract, context)
      when contract_name in ["campaign_request_lint.v1"] do
    OrbitalDynamics.Schema.LintReportPropertyDispatch.property(
      field,
      contract_name,
      contract,
      contracts: %{
        campaign_request: "campaign_request_lint.v1",
        study_manifest: "study_manifest_lint.v1"
      },
      validation_issue_schema: &OrbitalDynamics.Schema.ValidationJsonSchema.issue/0,
      sha256_schema: fn -> provider(context, :sha256_json_schema, []) end,
      stable_id_pattern: context_value(context, :stable_id_pattern),
      manifest_lint_issue_schema:
        &OrbitalDynamics.Schema.ValidationJsonSchema.manifest_lint_issue/0,
      default_property: fn arg1, arg2, arg3 -> fallback(arg1, arg2, arg3, context) end
    )
  end
end
