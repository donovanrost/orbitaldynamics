defmodule OrbitalDynamics.CampaignEvidence.Families.ValidationSafetyCase.Risk do
  @moduledoc """
  The risk of a validation_safety_case provenance summary: review, blocking, schema, model, readiness or quality-gate pressure.
  """

  alias Orbital.Lineage.{Flags, Risk}
  alias OrbitalDynamics.CampaignEvidence.Families.RiskSeverity

  @copied ~w(
    accepted_evidence_count blocked_evidence_count branch_local_blocking_pressure
    branch_local_fixture_pressure branch_local_review_pressure
    branch_local_schema_pressure evidence_refs_by_contract evidence_refs_by_status
    evidence_status_counts input_contract_counts model_blocked_count
    quality_gate_blocked_count quality_gate_review_count review_required_evidence_count
    schema_error_count schema_warning_count source_report_count source_report_paths
    source_report_row_count status_counts trust_boundaries trust_boundary_status
  )

  @doc "The risk declaration (see `Orbital.Lineage.Risk`)."
  def declaration do
    %{
      gate: [
        [
          {true, "branch_local_review_pressure"},
          {true, "branch_local_blocking_pressure"},
          {true, "branch_local_schema_pressure"},
          {true, "branch_local_fixture_pressure"},
          {:positive, "review_required_evidence_count"},
          {:positive, "blocked_evidence_count"},
          {:positive, "schema_error_count"},
          {:positive, "schema_warning_count"},
          {:positive, "model_blocked_count"},
          {:positive, "quality_gate_review_count"},
          {:positive, "quality_gate_blocked_count"}
        ]
      ],
      suppressed_by: {:ref, :validation_safety_case},
      rows: [
        %{
          name: :validation_safety_case,
          copy: @copied,
          keys: %{
            "evidence_statuses" => "evidence_status_counts",
            "input_contracts" => "input_contract_counts"
          },
          bind: [
            statuses: {:keys, "status_counts"},
            evidence: {:keys, "evidence_status_counts"},
            contracts: {:keys, "input_contract_counts"},
            headline: {:fun, &headline_statuses/1},
            action: {:fun, &action/1}
          ],
          fields: %{
            "evidence_refs" =>
              {:union,
               [{:values, "evidence_refs_by_status"}, {:values, "evidence_refs_by_contract"}]},
            "evidence_status" => {:priority, {:bound, :evidence}, RiskSeverity.priority()},
            "feedback_key" => {:const, "validation_safety_case"},
            "feedback_scope" => {:const, "validation_safety_case"},
            "feedback_source" =>
              {:const, "candidate_source.validation_safety_case_replay_summary"},
            "input_contract" => {:priority, {:bound, :contracts}, RiskSeverity.priority()},
            "reason" =>
              {:const,
               "candidate source validation-safety-case replay reports review, blocking, schema, model, readiness, or quality-gate pressure"},
            "severity" =>
              {:if_any_in,
               [
                 {:priority, {:bound, :headline}, RiskSeverity.priority()},
                 {:priority, {:bound, :evidence}, RiskSeverity.priority()},
                 {:bound, :action}
               ], RiskSeverity.validation_high(), {:const, "high"}, {:const, "medium"}},
            "type" => {:const, "validation_safety_case_pressure"},
            "validation_safety_case_status" =>
              {:priority, {:bound, :headline}, RiskSeverity.priority()},
            "validation_safety_case_statuses" => {:bound, :headline}
          }
        }
      ]
    }
  end

  # The report's statuses when it is blocked or needs review, else the evidence statuses (if any).
  defp headline_statuses(summary) do
    statuses = Risk.keys(summary, "status_counts")
    evidence = Risk.keys(summary, "evidence_status_counts")

    cond do
      Enum.any?(statuses, &(&1 in ["blocked", "review_required"])) -> statuses
      evidence == [] -> statuses
      true -> evidence
    end
  end

  defp action(summary) do
    if "blocked" in Risk.keys(summary, "status_counts") or
         "blocked" in Risk.keys(summary, "evidence_status_counts") or
         Flags.holds?([{:positive, "blocked_evidence_count"}], summary),
       do: "review_blocked_validation_safety_case",
       else: "review_validation_safety_case"
  end
end
