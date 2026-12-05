defmodule OrbitalDynamics.CampaignEvidence.Families.RankingComparison.HandoffRows do
  @moduledoc "The Cadence import manifest row of a ranking comparison review row."

  alias OrbitalDynamics.CampaignEvidence.Families.HandoffRows

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    %{
      computed:
        HandoffRows.header("ranking_comparison", "review_ranking_comparison", "present",
          has_import: false
        ),
      passthrough: [
        "source",
        "subject_id",
        "scenario_id",
        "scenario_index",
        "required_operator_action",
        "reason",
        "status",
        "left_rank",
        "right_rank",
        "rank_delta",
        "left_value",
        "right_value",
        "value_delta",
        "source_ranking_comparison"
      ]
    }
  end
end
