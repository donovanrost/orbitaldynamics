defmodule OrbitalDynamics.CampaignEvidence.Families.OperationalReadiness.HandoffRows do
  @moduledoc "The Cadence import manifest row of a operational readiness review row."

  alias OrbitalDynamics.CampaignEvidence.Families.HandoffRows

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    %{
      computed:
        HandoffRows.header("operational_readiness_review", nil, "present", has_import: false) ++
          [
            {"import_action",
             {:call, :generic_review_import_action, [{:const, "operational_readiness_review"}]}}
          ],
      passthrough: [
        "subject_id",
        "source",
        "reason",
        "required_operator_action",
        "source_artifact_type",
        "source_artifact_id",
        "readiness_level",
        "import_classification",
        "operational_readiness_status",
        "readiness_gate_id",
        "readiness_gate_status",
        "readiness_gate_classification",
        "readiness_gate_reason",
        "analysis_mode",
        "analysis_mode_source",
        "gate_count",
        "passed_gate_count",
        "review_gate_count",
        "analysis_gate_count",
        "blocked_gate_count",
        "gates",
        "evidence",
        "source_operational_readiness_gate",
        "source_operational_readiness_report"
      ],
      merge: [
        {:merge_call, :operational_readiness_resource_context, [:row]},
        {:merge_call, :operational_readiness_adapter_boundary_context, [:row]},
        {:merge_call, :operational_readiness_operator_training_context, [:row]},
        {:merge_call, :operational_readiness_cadence_import_context, [:row]}
      ]
    }
  end
end
