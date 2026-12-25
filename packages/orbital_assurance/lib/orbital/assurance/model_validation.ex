defmodule Orbital.Assurance.ModelValidation do
  @moduledoc """
  Validation records for the numerical models used in artifacts.

  The registry is evidence-oriented, not certification. It records the trust
  level, covered regime, tolerances and known limits that current tests and
  benchmark fixtures support, and the vocabulary that model-acceptance,
  safety-case and schema-migration reports use. the validation module of the top package
  (`orbital_dynamics`) builds those reports and the reference-fixture checks on top of it.
  """

  alias Orbital.Assurance.ModelValidation.{
    Capabilities,
    Registry,
    ResultSetRecords,
    TolerancePolicy
  }

  @model_acceptance_schema_contract "model_acceptance_report.v1"
  @safety_case_schema_contract "validation_safety_case_summary.v2"
  @schema_migration_schema_contract "schema_migration_report.v1"
  @model_acceptance_intended_uses [
    "demonstration",
    "analysis",
    "artifact_contract",
    "operational_import"
  ]
  @model_acceptance_statuses ["accepted_for_use", "review_required", "blocked"]
  @model_acceptance_row_statuses ["accepted", "review_required", "blocked"]
  @safety_case_statuses ["accepted_for_use", "review_required", "blocked", "missing_evidence"]
  @schema_migration_statuses ["current", "review_required"]
  @schema_migration_row_statuses ["current", "deprecated", "future"]
  @schema_migration_actions [
    "continue_current_contract",
    "plan_replacement",
    "prepare_future_contract",
    "review_deprecated_contract"
  ]

  @doc "Status and contract vocabulary shared by validation reports."
  def vocabulary do
    %{
      model_acceptance_schema_contract: @model_acceptance_schema_contract,
      safety_case_schema_contract: @safety_case_schema_contract,
      schema_migration_schema_contract: @schema_migration_schema_contract,
      model_acceptance_intended_uses: @model_acceptance_intended_uses,
      model_acceptance_statuses: @model_acceptance_statuses,
      model_acceptance_row_statuses: @model_acceptance_row_statuses,
      safety_case_statuses: @safety_case_statuses,
      schema_migration_statuses: @schema_migration_statuses,
      schema_migration_row_statuses: @schema_migration_row_statuses,
      schema_migration_actions: @schema_migration_actions
    }
  end

  @doc """
  Returns the validation capability vocabulary exposed by this module.
  """
  def capabilities do
    Capabilities.build(%{
      schema_contracts: [
        @model_acceptance_schema_contract,
        @safety_case_schema_contract,
        @schema_migration_schema_contract
      ],
      intended_uses: @model_acceptance_intended_uses,
      acceptance_statuses: @model_acceptance_statuses,
      row_statuses: @model_acceptance_row_statuses,
      safety_case_statuses: @safety_case_statuses,
      schema_migration_statuses: @schema_migration_statuses,
      schema_migration_row_statuses: @schema_migration_row_statuses,
      schema_migration_actions: @schema_migration_actions,
      tolerance_policy: &tolerance_policy/0
    })
  end

  @doc """
  Returns all registered validation records by stable ID.
  """
  def registry, do: Registry.all()

  @doc """
  Returns the project-wide validation tolerance policy.

  The policy is intentionally conservative: numeric fixture tolerances are
  absolute field-level bounds, sampled event detectors default to sample-cadence
  timing bounds, opt-in access roots are bounded only on their interpolated
  state path, and artifact fixtures are contract regressions rather than
  physics reference truth.
  """
  def tolerance_policy do
    TolerancePolicy.build()
  end

  @doc """
  Fetches one validation record by stable ID or implementation module.
  """
  def record(id_or_module), do: Registry.fetch(id_or_module)

  @doc """
  Returns validation records relevant to a result set.
  """
  def records_for_result_set(result_set) do
    result_set_decisions(result_set) |> Enum.map(& &1.record)
  end

  @doc """
  Selected records and ordered trajectory coverage decisions for a result set.
  A failed or incomplete study retains the general record.
  """
  def result_set_decisions(%{assumptions: assumptions} = result_set) when is_map(assumptions) do
    ResultSetRecords.build(result_set, Registry.result_set_context())
  end
end
