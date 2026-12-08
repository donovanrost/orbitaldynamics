defmodule OrbitalDynamics.ValidationFacadeTest do
  use ExUnit.Case, async: true

  alias Orbital.Assurance.ModelValidation

  alias Orbital.Assurance.Validation.{
    ModelAcceptanceReport,
    SafetyCaseSummary,
    SchemaMigrationReport
  }

  alias Orbital.Astro.Propagators.{BackendAcceptancePolicy, DependencyPolicy}
  alias OrbitalDynamics.Validation

  # The builders live in orbital_assurance / orbital_astro (and are tested there); the top
  # package keeps the public `OrbitalDynamics.Validation` API as delegations to them.

  test "registry functions delegate to the model validation registry" do
    assert Validation.capabilities() == ModelValidation.capabilities()
    assert Validation.registry() == ModelValidation.registry()
    assert Validation.tolerance_policy() == ModelValidation.tolerance_policy()
    assert Validation.record("unknown.model") == ModelValidation.record("unknown.model")
  end

  test "report builders delegate to their owning packages" do
    models = ["unknown.model"]
    assert Validation.model_acceptance_report(models) == ModelAcceptanceReport.build(models)

    assert Validation.model_acceptance_report("unknown.model", intended_use: "demonstration") ==
             ModelAcceptanceReport.build(["unknown.model"], intended_use: "demonstration")

    assert Validation.safety_case_summary([]) == SafetyCaseSummary.build([])
    assert Validation.schema_migration_report() == SchemaMigrationReport.build()
  end

  test "backend policies delegate to orbital_astro" do
    assert Validation.backend_acceptance_policy() == BackendAcceptancePolicy.build()
    assert Validation.dependency_policy() == DependencyPolicy.build()

    assert Validation.backend_acceptance_evidence("two_body") ==
             BackendAcceptancePolicy.evidence("two_body")
  end
end
