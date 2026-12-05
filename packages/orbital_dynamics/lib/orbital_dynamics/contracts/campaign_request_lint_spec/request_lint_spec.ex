defmodule OrbitalDynamics.CampaignPlanner.RequestLintSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "campaign_request_lint.v1",
    family: "campaign_request_lint",
    version: 1,
    nested_contracts: []

  schema_contract_field()
  field :validation_mode, :string, required: true, const: "campaign_request_lint"

  field :semantic_validator, :string,
    required: true,
    const: "campaign_planner.request_validation_report"

  field :lint_task, :string, required: true
  field :type, enum(["repair", "strategy"]), required: true
  field :status, enum(["pass", "fail"]), required: true
  field :error_count, :integer, required: true, min: 0

  field :errors, list_of(:object), required: true do
    field :severity, enum(["error", "warning"]), required: true
    field :path, :string, required: true
    field :message, :string, required: true
    field :remediation, :string
    field :schema_contract, :string
    field :artifact_path, :string
  end

  field :request, :object, required: true do
    field :path, :string, required: true
    field :sha256, :string, required: true, pattern: "^[0-9a-f]{64}$"
  end

  field :source_plan, :object do
    field :schema_contract, :string, required: true
    field :status, enum(["pass", "fail"]), required: true
    field :path, :string, required: true
    field :sha256, :string, required: true, pattern: "^[0-9a-f]{64}$"
    field :artifact_key, :string
    field :plan_id, :stable_id
    field :requested_path, :string
    field :source, :string
  end

  # Transitional bridge (SPEC_GUIDE, "Bridging"): cross-field and replay checks stay in the
  # hand-written validator; primitive field checks are derived above and run first.
  def semantic_checks(artifact, path),
    do: OrbitalDynamics.Contracts.LintContracts.validate_campaign_request([], path, artifact)
end
