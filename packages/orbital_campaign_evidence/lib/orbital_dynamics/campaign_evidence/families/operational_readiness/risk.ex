defmodule OrbitalDynamics.CampaignEvidence.Families.OperationalReadiness.Risk do
  @moduledoc """
  The risk of a operational_readiness provenance summary: review, blocked, analysis-only or import-boundary pressure.
  """

  alias OrbitalDynamics.CampaignEvidence.Families.RiskSeverity

  @copied ~w(
    analysis_gate_count analysis_only_gate_ids blocked_gate_count blocked_gate_ids
    branch_local_execution_boundary_pressure branch_local_import_pressure
    branch_local_review_pressure gate_classification_counts gate_count
    gate_status_counts non_passed_gate_count non_passed_gate_ids passed_gate_count
    review_gate_count review_required_gate_ids source_report_paths trust_boundaries
  )

  @doc "The risk declaration (see `Orbital.Lineage.Risk`)."
  def declaration do
    %{
      gate: [
        [
          {true, "branch_local_review_pressure"},
          {true, "branch_local_import_pressure"},
          {true, "branch_local_execution_boundary_pressure"},
          {:positive, "review_gate_count"},
          {:positive, "blocked_gate_count"},
          {:positive, "non_passed_gate_count"}
        ]
      ],
      suppressed_by: {:ref, :operational_readiness_event},
      rows: [
        %{
          name: :operational_readiness,
          copy: @copied,
          keys: %{
            "gate_classifications" => "gate_classification_counts",
            "gate_statuses" => "gate_status_counts",
            "import_classifications" => "import_classification_counts",
            "operational_readiness_statuses" => "status_counts",
            "readiness_levels" => "readiness_level_counts"
          },
          bind: [
            levels: {:keys, "readiness_level_counts"},
            imports: {:keys, "import_classification_counts"},
            statuses: {:keys, "status_counts"},
            level: {:priority, {:bound, :levels}, RiskSeverity.priority()},
            import: {:priority, {:bound, :imports}, RiskSeverity.priority()},
            status: {:priority, {:bound, :statuses}, RiskSeverity.priority()}
          ],
          fields: %{
            "feedback_scope" => {:const, "operational_readiness"},
            "feedback_source" =>
              {:const, "candidate_source.operational_readiness_replay_summary"},
            "import_classification" => {:bound, :import},
            "operational_readiness_status" => {:bound, :status},
            "readiness_level" => {:bound, :level},
            "reason" =>
              {:const,
               "candidate source operational-readiness replay reports review, blocked, analysis-only, or import-boundary pressure"},
            "severity" =>
              {:if_any_in, [{:bound, :level}, {:bound, :import}, {:bound, :status}],
               RiskSeverity.blocked(), {:const, "high"}, {:const, "medium"}},
            "type" => {:const, "operational_readiness_pressure"}
          }
        }
      ]
    }
  end
end
