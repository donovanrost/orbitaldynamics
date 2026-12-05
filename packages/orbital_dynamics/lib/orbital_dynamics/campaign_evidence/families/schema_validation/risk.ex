defmodule OrbitalDynamics.CampaignEvidence.Families.SchemaValidation.Risk do
  @moduledoc """
  The risk of a schema_validation provenance summary: failing, warning or remediation pressure.
  """

  alias OrbitalDynamics.CampaignEvidence.Families.RiskSeverity

  @copied ~w(
    branch_local_remediation_pressure branch_local_schema_error_pressure
    branch_local_schema_warning_pressure branch_local_validation_pressure error_count
    remediation_action_counts remediation_category_counts remediation_count
    remediation_path_counts source_report_count source_report_paths
    source_report_row_count status_counts trust_boundaries trust_boundary_status
    validated_contract_counts validation_mode_counts warning_count
  )

  @doc "The risk declaration (see `Orbital.Lineage.Risk`)."
  def declaration do
    %{
      gate: [
        [
          {true, "branch_local_validation_pressure"},
          {true, "branch_local_schema_error_pressure"},
          {true, "branch_local_schema_warning_pressure"},
          {true, "branch_local_remediation_pressure"},
          {:positive, "error_count"},
          {:positive, "warning_count"},
          {:positive, "remediation_count"}
        ]
      ],
      suppressed_by: {:ref, :schema_validation},
      rows: [
        %{
          name: :schema_validation,
          copy: @copied,
          keys: %{
            "remediation_actions" => "remediation_action_counts",
            "remediation_categories" => "remediation_category_counts",
            "remediation_paths" => "remediation_path_counts",
            "validated_contracts" => "validated_contract_counts",
            "validation_modes" => "validation_mode_counts"
          },
          bind: [
            statuses:
              {:union,
               [
                 {:keys, "status_counts"},
                 {:tokens,
                  [
                    {"error_count", "fail"},
                    {"warning_count", "warning"},
                    {"remediation_count", "warning"}
                  ]}
               ]},
            modes: {:keys, "validation_mode_counts"},
            contracts: {:keys, "validated_contract_counts"},
            actions: {:keys, "remediation_action_counts"},
            categories: {:keys, "remediation_category_counts"},
            issue_severity:
              {:cond,
               [
                 {[{:positive, "error_count"}], {:const, "error"}},
                 {[{:positive, "warning_count"}], {:const, "warning"}}
               ], {:const, nil}}
          ],
          fields: %{
            "feedback_key" => {:const, "schema_validation"},
            "feedback_scope" => {:const, "schema_validation"},
            "feedback_source" => {:const, "candidate_source.schema_validation_replay_summary"},
            "issue_severity" => {:bound, :issue_severity},
            "reason" =>
              {:const,
               "candidate source schema-validation replay reports failing, warning, or remediation pressure"},
            "remediation_action" => {:priority, {:bound, :actions}, RiskSeverity.priority()},
            "remediation_category" => {:priority, {:bound, :categories}, RiskSeverity.priority()},
            "severity" =>
              {:if_any_in,
               [
                 {:priority, {:bound, :statuses}, RiskSeverity.priority()},
                 {:bound, :issue_severity}
               ], RiskSeverity.validation_high(), {:const, "high"}, {:const, "medium"}},
            "type" => {:const, "schema_validation_pressure"},
            "validated_contract" => {:priority, {:bound, :contracts}, RiskSeverity.priority()},
            "validation_mode" => {:priority, {:bound, :modes}, RiskSeverity.priority()},
            "validation_status" => {:priority, {:bound, :statuses}, RiskSeverity.priority()},
            "validation_statuses" => {:bound, :statuses}
          }
        }
      ]
    }
  end
end
