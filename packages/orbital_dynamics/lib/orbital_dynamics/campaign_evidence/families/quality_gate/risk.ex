defmodule OrbitalDynamics.CampaignEvidence.Families.QualityGate.Risk do
  @moduledoc """
  The risk of a quality_gate provenance summary: review or import pressure.
  """

  alias OrbitalDynamics.CampaignEvidence.Families.RiskSeverity

  @copied ~w(
    analysis_gate_count analysis_only_gate_ids analysis_only_quality_gate_row_ids
    blocked_gate_count blocked_gate_ids blocked_quality_gate_row_ids
    branch_local_import_pressure branch_local_review_pressure gate_classification_counts
    gate_count gate_status_counts non_passed_gate_count non_passed_gate_ids
    non_passed_quality_gate_row_ids passed_gate_count review_gate_count
    review_required_gate_ids review_required_quality_gate_row_ids source_report_paths
    trust_boundaries
  )

  @doc "The risk declaration (see `Orbital.Lineage.Risk`)."
  def declaration do
    %{
      gate: [
        [
          {true, "branch_local_review_pressure"},
          {true, "branch_local_import_pressure"},
          {:positive, "review_gate_count"},
          {:positive, "blocked_gate_count"},
          {:positive, "non_passed_gate_count"}
        ]
      ],
      suppressed_by: {:ref, :quality_gate_event},
      rows: [
        %{
          name: :quality_gate,
          copy: @copied,
          keys: %{
            "gate_classifications" => "gate_classification_counts",
            "import_classifications" => "import_classification_counts",
            "quality_gate_statuses" => "gate_status_counts",
            "readiness_levels" => "readiness_level_counts"
          },
          bind: [
            levels: {:keys, "readiness_level_counts"},
            imports: {:keys, "import_classification_counts"},
            gate_statuses: {:keys, "gate_status_counts"},
            gate_classes: {:keys, "gate_classification_counts"},
            level: {:priority, {:bound, :levels}, RiskSeverity.priority()},
            import: {:priority, {:bound, :imports}, RiskSeverity.priority()},
            gate_status: {:priority, {:bound, :gate_statuses}, RiskSeverity.priority()},
            gate_class: {:priority, {:bound, :gate_classes}, RiskSeverity.priority()}
          ],
          fields: %{
            "feedback_scope" => {:const, "quality_gate"},
            "feedback_source" => {:const, "candidate_source.quality_gate_replay_summary"},
            "gate_classification" => {:bound, :gate_class},
            "import_classification" => {:bound, :import},
            "quality_gate_status" => {:bound, :gate_status},
            "readiness_level" => {:bound, :level},
            "reason" =>
              {:const,
               "candidate source quality-gate replay reports review, blocked, analysis-only, or import-boundary pressure"},
            "severity" =>
              {:if_any_in,
               [
                 {:bound, :level},
                 {:bound, :import},
                 {:bound, :gate_status},
                 {:bound, :gate_class}
               ], RiskSeverity.blocked(), {:const, "high"}, {:const, "medium"}},
            "type" => {:const, "quality_gate_pressure"}
          }
        }
      ]
    }
  end
end
