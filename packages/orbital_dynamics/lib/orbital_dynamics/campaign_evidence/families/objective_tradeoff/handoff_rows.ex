defmodule OrbitalDynamics.CampaignEvidence.Families.ObjectiveTradeoff.HandoffRows do
  @moduledoc "The Cadence import manifest row of a objective tradeoff review row."

  alias OrbitalDynamics.CampaignEvidence.Families.HandoffRows

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    %{
      computed:
        HandoffRows.header("objective_tradeoff", "review_objective_tradeoff", "present",
          has_import: false
        ),
      passthrough: [
        "source",
        "subject_id",
        "scenario_id",
        "branch_id",
        "score",
        "score_delta_from_selected",
        "activity_count",
        "selected_observation_count",
        "selected_contact_count",
        "score_terms",
        "activity_ids",
        "required_operator_action",
        "reason",
        "source_objective_tradeoff"
      ]
    }
  end
end
