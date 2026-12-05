defmodule OrbitalDynamics.CampaignEvidence.Families.QualityGate.HandoffRows do
  @moduledoc "The Cadence import manifest row of a quality gate review row."

  alias OrbitalDynamics.CampaignEvidence.Families.HandoffRows

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    %{
      computed:
        HandoffRows.header("quality_gate_review", "review_quality_gate", "present",
          has_import: false
        ),
      passthrough: [
        "subject_id",
        "source",
        "reason",
        "required_operator_action",
        "source_artifact_type",
        "source_artifact_id",
        "readiness_level",
        "import_classification",
        "quality_gate_report_id",
        "quality_gate_id",
        "quality_gate_status",
        "quality_gate_classification",
        "quality_gate_reason",
        "readiness_gate_id",
        "readiness_gate_status",
        "readiness_gate_classification",
        "readiness_gate_reason",
        "analysis_mode",
        "analysis_mode_source",
        "source_quality_gate_row",
        "source_quality_gate_report"
      ],
      merge: [
        {:merge_call, :operational_readiness_cadence_import_context, [:row]},
        {:merge_call, :operational_readiness_resource_context, [:row]}
      ]
    }
  end
end
