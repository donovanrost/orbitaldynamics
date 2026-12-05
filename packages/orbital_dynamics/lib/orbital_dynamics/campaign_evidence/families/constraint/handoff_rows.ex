defmodule OrbitalDynamics.CampaignEvidence.Families.Constraint.HandoffRows do
  @moduledoc "The Cadence import manifest row of a constraint review row."

  alias OrbitalDynamics.CampaignEvidence.Families.HandoffRows

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    %{
      computed:
        HandoffRows.header("constraint", "review_constraint", "present", has_import: false),
      passthrough: [
        "source",
        "subject_id",
        "scenario_id",
        "branch_id",
        "constraint_id",
        "metric",
        "operator",
        "threshold",
        "value",
        "score",
        "violation_severity",
        "constraint_status",
        "required_operator_action",
        "reason",
        "source_constraint_row"
      ]
    }
  end
end
