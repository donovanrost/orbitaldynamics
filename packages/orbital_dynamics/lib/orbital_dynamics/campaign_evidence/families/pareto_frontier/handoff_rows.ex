defmodule OrbitalDynamics.CampaignEvidence.Families.ParetoFrontier.HandoffRows do
  @moduledoc "The Cadence import manifest row of a pareto frontier review row."

  alias OrbitalDynamics.CampaignEvidence.Families.HandoffRows

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    %{
      computed:
        HandoffRows.header("pareto_frontier", "review_pareto_frontier", "present",
          has_import: false
        ),
      passthrough: [
        "source",
        "subject_id",
        "scenario_id",
        "branch_id",
        "required_operator_action",
        "reason",
        "frontier",
        "objective_keys",
        "objective_values",
        "dominated_by_ids",
        "dominates_ids",
        "source_pareto_frontier"
      ]
    }
  end
end
