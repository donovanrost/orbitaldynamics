defmodule OrbitalDynamics.Validation do
  @moduledoc """
  Validation-level registry for numerical models used in artifacts.

  The registry is evidence-oriented, not certification. It records the trust
  level, covered regime, tolerances, and known limits that current tests and
  benchmark fixtures support.
  """

  alias OrbitalDynamics.ModelValidation

  @vocabulary ModelValidation.vocabulary()

  defdelegate capabilities, to: ModelValidation
  defdelegate registry, to: ModelValidation
  defdelegate tolerance_policy, to: ModelValidation
  defdelegate record(id_or_module), to: ModelValidation
  defdelegate records_for_result_set(result_set), to: ModelValidation

  @doc """
  Returns backend acceptance tiers for propagator implementations.

  The policy separates correctness comparison from performance claims. Scalar
  Elixir propagators remain the reference default; Nx/EXLA-style implementations
  are acceptable accelerator candidates only when they match reference outputs
  within the declared tolerance policy and have benchmark evidence for the
  workload shape being claimed.
  """
  def backend_acceptance_policy do
    OrbitalDynamics.Propagators.BackendAcceptancePolicy.build()
  end

  @doc """
  Returns backend acceptance evidence for one propagator implementation.

  The returned map explains the backend tier and the evidence gates required
  before callers make correctness or performance claims for that implementation.
  """
  def backend_acceptance_evidence(implementation),
    do: OrbitalDynamics.Propagators.BackendAcceptancePolicy.evidence(implementation)

  @doc """
  Returns the package/dependency policy for numerical backend modules.

  Nx is intentionally required while Nx-backed modules compile unconditionally.
  EXLA stays optional because EXLA-backed modules are experimental accelerator
  surfaces and not the reference planning backend.
  """
  def dependency_policy do
    registry = OrbitalDynamics.Propagators.Registry

    OrbitalDynamics.Validation.DependencyPolicy.build(%{
      "nx" => registry.implementations_for_package("nx"),
      "exla" => registry.implementations_for_package("exla")
    })
  end

  @doc """
  Returns curated reference fixtures by stable ID.
  """
  def reference_fixtures, do: OrbitalDynamics.Validation.ReferenceFixtures.all()

  defp implementation_name(implementation) do
    case OrbitalDynamics.Propagators.ImplementationKey.normalize(implementation) do
      {:ok, name} -> name
      :error -> to_string(implementation)
    end
  end

  @doc """
  Builds a deterministic model-acceptance report for a declared intended use.

  The report classifies registry-backed model records as accepted, requiring
  review, or blocked. It is an artifact evidence summary, not certification.
  """
  def model_acceptance_report(models, opts \\ [])

  def model_acceptance_report(models, opts) when is_list(models) do
    OrbitalDynamics.Validation.ModelAcceptanceReport.build(models, opts, %{
      schema_contract: @vocabulary.model_acceptance_schema_contract,
      intended_uses: @vocabulary.model_acceptance_intended_uses,
      known_limits: capabilities().known_limits,
      record: &record/1,
      implementation_name: &implementation_name/1,
      tolerance_policy: &tolerance_policy/0
    })
  end

  def model_acceptance_report(model, opts), do: model_acceptance_report([model], opts)

  @doc """
  Builds an artifact-only safety-case summary from validation evidence.

  The summary is a routing aid, not certification. It preserves blocked and
  review-required evidence from model-acceptance, readiness, quality-gate,
  schema-validation, and fixture reports without granting import or operator
  authority.
  """
  def safety_case_summary(evidence, opts \\ []) do
    OrbitalDynamics.Validation.SafetyCaseSummary.build(evidence, opts, %{
      schema_contract: @vocabulary.safety_case_schema_contract,
      known_limits: capabilities().known_limits
    })
  end

  @doc """
  Builds an artifact-only schema migration and deprecation report.

  The report is a compatibility-routing aid. It snapshots executable schema
  contracts and caller-declared deprecation/future-contract hints; it does not
  rewrite artifacts or grant backward-compatibility guarantees by itself.
  """
  def schema_migration_report(opts \\ []) do
    OrbitalDynamics.Validation.SchemaMigrationReport.build(opts, %{
      schema_contract: @vocabulary.schema_migration_schema_contract,
      contracts: &OrbitalDynamics.Contracts.contracts/0,
      compatibility_policy: &OrbitalDynamics.Artifact.ExportPolicy.compatibility_policy/0
    })
  end

  @doc """
  Fetches one curated reference fixture by stable ID.
  """
  def reference_fixture(id) when is_binary(id),
    do: OrbitalDynamics.Validation.ReferenceFixtures.fetch(id)

  @doc """
  Verifies observed fixture values against a curated reference fixture.

  Observations are simple maps keyed by the fixture's expected fields. Numeric
  scalar and 3-vector values are compared with the fixture's declared tolerance.
  """
  def verify_reference_fixture(id, observations) when is_binary(id) and is_map(observations) do
    OrbitalDynamics.Validation.ReferenceFixtureVerification.verify(
      id,
      observations,
      reference_fixtures()
    )
  end

  def verify_reference_fixture(_id, _observations),
    do: {:error, {:invalid_field, "observations"}}

  @doc """
  Builds flat observations for product-level artifact contract fixtures.
  """
  def artifact_observations(contract, artifact) do
    OrbitalDynamics.Validation.ArtifactObservations.build(contract, artifact)
  end

  @doc """
  Builds a deterministic report for all curated reference fixtures.
  """
  def reference_fixture_report(observations_by_fixture) when is_map(observations_by_fixture) do
    OrbitalDynamics.Validation.ReferenceFixtureReport.build(
      observations_by_fixture,
      reference_fixtures(),
      &verify_reference_fixture/2
    )
  end
end
