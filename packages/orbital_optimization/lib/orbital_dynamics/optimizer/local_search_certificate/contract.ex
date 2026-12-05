defmodule OrbitalDynamics.Optimizer.LocalSearchCertificate.Contract do
  @moduledoc """
  Executable contract for `local_search_optimization_certificate.v1` artifacts.

  Certificate validation can report many issues, so `fit_report/2` bounds the
  report to the JSON safety limits with a truncation marker.
  """

  @behaviour OrbitalDynamics.Artifact.Contract

  alias OrbitalDynamics.Artifact.ValidationEnvelope
  alias OrbitalDynamics.Optimizer.LocalSearchCertificate.ContractChecks

  @impl true
  def contracts do
    %{
      "local_search_optimization_certificate.v1" => %{
        "schema_contract" => "local_search_optimization_certificate.v1",
        "artifact_family" => "local_search_optimization_certificate",
        "schema_version" => 1,
        "additional_properties" => false,
        "required_fields" => [
          "schema_contract",
          "id",
          "model",
          "objective",
          "objective_direction",
          "evaluator_execution_policy",
          "claim",
          "global_optimality_claimed",
          "search_space",
          "source_evidence_registry",
          "evaluation_budget",
          "budget_used",
          "budget_remaining",
          "budget_limited",
          "search_space_exhausted",
          "termination_reason",
          "evaluated_count",
          "eligible_count",
          "rejected_count",
          "unevaluated_count",
          "selected_alternative_id",
          "selected_score",
          "eligible_ids_by_rank",
          "evaluations",
          "deterministic_ordering",
          "incumbent_update_rule",
          "model_limits",
          "assumptions"
        ],
        "optional_fields" => [],
        "nested_contracts" => []
      }
    }
  end

  @impl true
  def validate_contract("local_search_optimization_certificate.v1", _contract, artifact) do
    ContractChecks.validate([], "$", artifact)
  end

  @impl true
  def fit_report("local_search_optimization_certificate.v1", report) do
    {_errors, report} =
      ValidationEnvelope.fit_issues(report["errors"], fn errors ->
        %{report | "errors" => errors, "status" => if(errors == [], do: "pass", else: "fail")}
      end)

    report
  end
end
