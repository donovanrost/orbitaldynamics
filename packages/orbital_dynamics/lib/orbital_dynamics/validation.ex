defmodule OrbitalDynamics.Validation do
  @moduledoc """
  Validation-level registry for numerical models used in artifacts.

  The registry is evidence-oriented, not certification. It records the trust
  level, covered regime, tolerances, and known limits that current tests and
  benchmark fixtures support. This module is the stable facade: the registry and
  the model-acceptance, safety-case and schema-migration builders live in
  `orbital_assurance`, the backend policies in `orbital_astro`.
  """

  alias Orbital.Assurance.ModelValidation

  alias Orbital.Assurance.Validation.{
    ModelAcceptanceReport,
    SafetyCaseSummary,
    SchemaMigrationReport
  }

  alias Orbital.Astro.Propagators.{BackendAcceptancePolicy, DependencyPolicy}

  defdelegate capabilities, to: ModelValidation
  defdelegate registry, to: ModelValidation
  defdelegate tolerance_policy, to: ModelValidation
  defdelegate record(id_or_module), to: ModelValidation
  defdelegate result_set_decisions(result_set), to: ModelValidation
  defdelegate records_for_result_set(result_set), to: ModelValidation

  @doc """
  Returns backend acceptance tiers for propagator implementations.

  The policy separates correctness comparison from performance claims. Scalar
  Elixir propagators remain the reference default; Nx/EXLA-style implementations
  are acceptable accelerator candidates only when they match reference outputs
  within the declared tolerance policy and have benchmark evidence for the
  workload shape being claimed.
  """
  def backend_acceptance_policy, do: BackendAcceptancePolicy.build()

  @doc """
  Returns backend acceptance evidence for one propagator implementation.

  The returned map explains the backend tier and the evidence gates required
  before callers make correctness or performance claims for that implementation.
  """
  defdelegate backend_acceptance_evidence(implementation),
    to: BackendAcceptancePolicy,
    as: :evidence

  @doc """
  Returns the package/dependency policy for numerical backend modules.

  Nx is intentionally required while Nx-backed modules compile unconditionally.
  EXLA stays optional because EXLA-backed modules are experimental accelerator
  surfaces and not the reference planning backend.
  """
  def dependency_policy, do: DependencyPolicy.build()

  @doc """
  Builds a deterministic model-acceptance report for a declared intended use.

  The report classifies registry-backed model records as accepted, requiring
  review, or blocked. It is an artifact evidence summary, not certification.
  """
  defdelegate model_acceptance_report(models, opts \\ []), to: ModelAcceptanceReport, as: :build

  @doc """
  Builds an artifact-only safety-case summary from validation evidence.

  The summary is a routing aid, not certification. It preserves blocked and
  review-required evidence from model-acceptance, readiness, quality-gate,
  schema-validation, and fixture reports without granting import or operator
  authority.
  """
  defdelegate safety_case_summary(evidence, opts \\ []), to: SafetyCaseSummary, as: :build

  @doc """
  Builds an artifact-only schema migration and deprecation report.

  The report is a compatibility-routing aid. It snapshots executable schema
  contracts and caller-declared deprecation/future-contract hints; it does not
  rewrite artifacts or grant backward-compatibility guarantees by itself.
  """
  defdelegate schema_migration_report(opts \\ []), to: SchemaMigrationReport, as: :build
end
