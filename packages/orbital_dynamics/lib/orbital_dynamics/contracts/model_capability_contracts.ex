defmodule OrbitalDynamics.Contracts.ModelCapabilityContracts do
  @moduledoc false

  alias Orbital.Artifact.PrimitiveValidation
  alias Orbital.Artifact.StableIdValidation
  alias OrbitalDynamics.Contracts.ValidationPolicyContracts

  def validate_subsystem_model(issues, path, record) do
    issues
    |> StableIdValidation.validate_stable_ids(path, record, ["id"])
    |> PrimitiveValidation.expect_equal(
      path,
      record,
      "schema_contract",
      "subsystem_model_capability.v1"
    )
    |> PrimitiveValidation.expect_type(path, record, "subsystem", :binary)
    |> PrimitiveValidation.expect_type(path, record, "model", :binary)
    |> PrimitiveValidation.expect_type(path, record, "source", :binary)
    |> PrimitiveValidation.expect_type(path, record, "fidelity_tier", :binary)
    |> PrimitiveValidation.expect_type(path, record, "validation_level", :binary)
    |> PrimitiveValidation.expect_one_of(
      path,
      record,
      "validation_level",
      ValidationPolicyContracts.level_names()
    )
    |> PrimitiveValidation.expect_type(path, record, "applicability", :map)
    |> PrimitiveValidation.expect_type(path, record, "state_variables", :list)
    |> PrimitiveValidation.expect_type(path, record, "activity_effects", :map)
    |> PrimitiveValidation.expect_type(path, record, "parameters", :map)
    |> PrimitiveValidation.expect_type(path, record, "known_limits", :list)
    |> PrimitiveValidation.validate_string_list_items(path, record, "state_variables")
    |> PrimitiveValidation.validate_string_list_items(path, record, "known_limits")
    |> validate_subsystem_model_contract(path, record)
    |> PrimitiveValidation.expect_optional_type(path, record, "provenance", :map)
  end

  defp validate_subsystem_model_contract(issues, path, record) do
    case OrbitalDynamics.SubsystemModel.validate_capability(record) do
      :ok ->
        issues

      {:error, {:invalid_field, "known_limits"}} ->
        [
          PrimitiveValidation.error(
            path <> ".known_limits",
            "must match SubsystemModel.capabilities known limits"
          )
          | issues
        ]

      {:error, {:invalid_field, field}} ->
        [PrimitiveValidation.error(path <> ".#{field}", "is invalid") | issues]

      {:error, reason} ->
        [
          PrimitiveValidation.error(
            path,
            "invalid subsystem model capability: #{inspect(reason)}"
          )
          | issues
        ]
    end
  end
end
