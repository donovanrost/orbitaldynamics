defmodule OrbitalDynamics.CampaignEvidence.Families.ScoreTerm.HandoffRows do
  @moduledoc "The Cadence import manifest row of a score term review row."

  alias OrbitalDynamics.CampaignEvidence.Families.HandoffRows

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    %{
      computed:
        HandoffRows.header("score_term", "review_score_term", "present", has_import: false),
      passthrough: [
        "source",
        "subject_id",
        "scenario_id",
        "branch_id",
        "term_key",
        "value",
        "timeline_score",
        "selected",
        "required_operator_action",
        "reason",
        "source_score_term"
      ]
    }
  end
end
