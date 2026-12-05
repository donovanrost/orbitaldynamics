defmodule OrbitalDynamics.Contracts.ModelCapabilityRegistryContracts do
  @moduledoc false

  @behaviour Orbital.Artifact.Contract

  alias OrbitalDynamics.Contracts.ModelCapabilityValidation

  @impl true
  def contracts do
    %{
      "subsystem_model_capability.v1" => %{
        "schema_contract" => "subsystem_model_capability.v1",
        "artifact_family" => "subsystem_model_capability",
        "schema_version" => 1,
        "required_fields" => [
          "id",
          "schema_contract",
          "subsystem",
          "model",
          "source",
          "fidelity_tier",
          "validation_level",
          "applicability",
          "state_variables",
          "activity_effects",
          "parameters",
          "known_limits"
        ],
        "optional_fields" => [
          "provenance"
        ],
        "nested_contracts" => []
      }
    }
  end

  @impl true
  def validate_contract("subsystem_model_capability.v1", _contract, artifact) do
    ModelCapabilityValidation.validate([], "$", artifact, "subsystem_model_capability.v1")
  end
end
