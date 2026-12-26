defmodule Orbital.Optimization.LocalSearchCertificate.Spec do
  @moduledoc """
  Contract of `local_search_optimization_certificate.v1` (producer:
  `Orbital.Optimization.LocalSearchCertificate`).

  Field shapes, enumerations and closed objects are derived. The replay checks (content
  identities, enumeration order, score arithmetic, evidence registry) stay in
  `Orbital.Optimization.LocalSearchCertificate.ContractChecks`, called from `semantic_checks/2`
  (a bridge to the hand-written checks). Certificate validation can report many issues, so
  `fit_report/2` bounds the report to the JSON safety limits with a truncation marker.
  """

  use Orbital.Artifact.Spec,
    contract: "local_search_optimization_certificate.v1",
    family: "local_search_optimization_certificate",
    version: 1,
    nested_contracts: [],
    closed: true

  alias Orbital.Artifact.ValidationEnvelope
  alias Orbital.Optimization.LocalSearchCertificate.ContractChecks

  @model_limits {Orbital.Optimization.LocalSearchCertificate, :model_limits, []}
  @claim_types [
    "best_eligible_alternative_in_enumerated_finite_neighborhood",
    "no_eligible_alternative_in_enumerated_finite_neighborhood",
    "no_optimality_claim"
  ]

  schema_contract_field()

  field :id, :string,
    required: true,
    pattern: Orbital.Artifact.Patterns.sha256("local_search_optimization_certificate:")

  field :model, :string,
    required: true,
    const: "exact_enumeration_of_deterministic_bounded_axis_step_neighborhood"

  field :objective, :string, required: true, min: 1
  field :objective_direction, enum(["maximize", "minimize"]), required: true

  field :evaluator_execution_policy, :object, required: true, closed: true do
    field :policy_version, :integer, required: true, const: 1

    field :worker_model, :string,
      required: true,
      const: "task_supervisor_async_nolink_per_candidate.v1"

    field :timeout_ms, :integer, required: true, min: 1, max: 5000

    field :timeout_action, :string,
      required: true,
      const: "brutal_kill_then_demonitor_flush_and_drain"

    field :caller_cancellation_action, :string,
      required: true,
      const: "monitor_caller_and_brutal_kill_worker"
  end

  field :claim, :object, required: true, closed: true do
    field :status, enum(["supported", "not_supported"]), required: true

    field :type, enum(@claim_types), required: true

    field :scope, :string, required: true, const: "enumerated_search_space_only"
    field :selected_alternative_id, :stable_id, required: true, nullable: true
    field :reason, :string, required: true, min: 1
    field :global_optimality_claimed, :boolean, required: true, const: false
  end

  field :global_optimality_claimed, :boolean, required: true, const: false

  field :search_space, :object, required: true, closed: true do
    field :generator_model, :string, required: true
    field :seed_id, :stable_id, required: true

    field :seed_parameters, :json_term,
      required: true,
      schema: %{
        "additionalProperties" => %{"type" => "number"},
        "minProperties" => 1,
        "propertyNames" => %{"pattern" => Orbital.Artifact.Patterns.parameter()},
        "type" => "object"
      }

    field :step_parameters, list_of(:string), required: true

    field :steps, :json_term,
      required: true,
      schema: %{
        "additionalProperties" => %{"type" => "number"},
        "minProperties" => 1,
        "propertyNames" => %{"pattern" => Orbital.Artifact.Patterns.parameter()},
        "type" => "object"
      }

    field :bounds, map_of(nested(Orbital.Optimization.LocalSearchCertificate.Spec.Bounds)),
      required: true

    field :ordering, :string, required: true
    field :id_prefix, :stable_id, required: true
    field :candidate_count, :integer, required: true, min: 0
    field :generation_attempt_count, :integer, required: true, min: 0
    field :generation_rejected_count, :integer, required: true, min: 0

    field :candidates,
          list_of(nested(Orbital.Optimization.LocalSearchCertificate.Spec.Candidates)),
          required: true

    field :generation_rejected_moves,
          list_of(
            nested(Orbital.Optimization.LocalSearchCertificate.Spec.GenerationRejectedMoves)
          ),
          required: true

    field :identity, :object, required: true, closed: true do
      field :algorithm, :string, required: true, const: "canonical_json_sha256.v1"
      field :sha256, :string, required: true, pattern: Orbital.Artifact.Patterns.sha256()
    end
  end

  field :source_evidence_registry, :object, required: true, closed: true do
    field :trust_boundary, :string,
      required: true,
      const: "caller_supplied_replay_evidence_not_authenticated"

    field :entry_count, :integer, required: true, min: 0

    field :entries, list_of(nested(Orbital.Optimization.LocalSearchCertificate.Spec.Entries)),
      required: true

    field :identity, :object, required: true, closed: true do
      field :algorithm, :string, required: true, const: "canonical_json_sha256.v1"
      field :sha256, :string, required: true, pattern: Orbital.Artifact.Patterns.sha256()
    end
  end

  field :evaluation_budget, :integer, required: true, min: 1, max: 65
  field :budget_used, :integer, required: true, min: 0
  field :budget_remaining, :integer, required: true, min: 0
  field :budget_limited, :boolean, required: true
  field :search_space_exhausted, :boolean, required: true

  field :termination_reason, enum(["search_space_exhausted", "evaluation_budget_exhausted"]),
    required: true

  field :evaluated_count, :integer, required: true, min: 0
  field :eligible_count, :integer, required: true, min: 0
  field :rejected_count, :integer, required: true, min: 0
  field :unevaluated_count, :integer, required: true, min: 0
  field :selected_alternative_id, :stable_id, required: true, nullable: true
  field :selected_score, :number, required: true, nullable: true
  field :eligible_ids_by_rank, list_of(:stable_id), required: true

  field :evaluations,
        list_of(nested(Orbital.Optimization.LocalSearchCertificate.Spec.Evaluations)),
        required: true

  field :deterministic_ordering, list_of(:string), required: true
  field :incumbent_update_rule, :string, required: true, min: 1
  field :model_limits, list_of(enum(@model_limits)), required: true

  field :assumptions, :object, required: true, closed: true do
    field :score_rule, :string, required: true, const: "sum_of_score_terms"

    field :evaluator, :string,
      required: true,
      const: "caller_supplied_pure_deterministic_supervised_unlinked_bounded_worker"

    field :eligibility_timing, :string,
      required: true,
      const: "during_deterministic_enumeration_before_ranking"

    field :source_evidence_trust_boundary, :string,
      required: true,
      const: "caller_supplied_replay_evidence_not_authenticated"

    field :external_solver, :boolean, required: true, const: false
    field :global_search, :boolean, required: true, const: false
  end

  def semantic_checks(artifact, path), do: ContractChecks.validate([], path, artifact)

  def fit_report("local_search_optimization_certificate.v1", report) do
    {_errors, report} =
      ValidationEnvelope.fit_issues(report["errors"], fn errors ->
        %{report | "errors" => errors, "status" => if(errors == [], do: "pass", else: "fail")}
      end)

    report
  end
end
