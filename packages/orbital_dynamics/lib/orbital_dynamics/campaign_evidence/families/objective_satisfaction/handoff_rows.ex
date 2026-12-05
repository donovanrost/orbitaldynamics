defmodule OrbitalDynamics.CampaignEvidence.Families.ObjectiveSatisfaction.HandoffRows do
  @moduledoc "The Cadence import manifest row of a objective satisfaction review row."

  alias OrbitalDynamics.CampaignEvidence.Families.HandoffRows

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    %{
      computed:
        HandoffRows.header("objective_satisfaction", "review_objective_satisfaction", "present",
          has_import: false
        ),
      passthrough: [
        "subject_id",
        "objective",
        "objective_status",
        "target_id",
        "required_count",
        "candidate_count",
        "selected_count",
        "satisfied_count",
        "candidate_target_ids",
        "selected_target_ids",
        "selected_activity_ids",
        "selected_contact_ids",
        "required_downlink_mb",
        "candidate_downlink_mb",
        "selected_downlink_mb",
        "satisfied_downlink_mb",
        "required_operator_action",
        "reason",
        "source_objective_satisfaction"
      ]
    }
  end
end
