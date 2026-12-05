defmodule OrbitalDynamics.CampaignEvidence.Families.Execution.HandoffRows do
  @moduledoc "The Cadence import manifest row of a execution review row."

  alias OrbitalDynamics.CampaignEvidence.Families.HandoffRows

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    %{
      computed: HandoffRows.header("execution", "review_execution", "present", has_import: false),
      passthrough: [
        "source",
        "subject_id",
        "scenario_id",
        "scenario_index",
        "required_operator_action",
        "reason",
        "execution_status",
        "execution_mode",
        "execution_stage",
        "execution_error",
        "resumability",
        "retry_recommendation",
        "study_id",
        "run_id",
        "failed_scenario_count",
        "completed_scenario_count",
        "scenario_count",
        "source_execution_failure",
        "source_execution_report"
      ]
    }
  end
end
