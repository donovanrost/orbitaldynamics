defmodule OrbitalDynamics.Contracts.ApprovalPolicyRegistryContracts do
  @moduledoc false

  @behaviour Orbital.Artifact.Contract

  alias OrbitalDynamics.Contracts.PolicyValidation

  @impl true
  def contracts do
    %{
      "policy_bundle.v1" => %{
        "schema_contract" => "policy_bundle.v1",
        "artifact_family" => "policy_bundle",
        "schema_version" => 1,
        "required_fields" => [
          "schema_contract",
          "id",
          "approval_policy"
        ],
        "optional_fields" => [
          "description",
          "provenance",
          "assumptions",
          "model_limits"
        ],
        "nested_contracts" => ["policy_decision.v1", "approval_requirement.v1"]
      }
    }
  end

  @impl true
  def validate_contract("policy_bundle.v1", _contract, artifact) do
    PolicyValidation.validate_artifact([], "$", artifact, "policy_bundle.v1")
  end
end
