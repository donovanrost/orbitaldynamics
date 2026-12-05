defmodule OrbitalDynamics.CampaignEvidence.Families.OperationalReadinessGateSummary.Collect do
  @moduledoc """
  Operational readiness gate summaries (`operational_readiness_gate_summary.v1`), planner only.
  An artifact of that contract is itself the summary.
  """

  alias OrbitalDynamics.CampaignEvidence.Families.Collect

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    keys = Collect.keys(["operational_readiness_gate_summary"])

    %{
      planner: %{
        prior_lists: true,
        keys: keys,
        report_keys: [],
        self: {"operational_readiness_gate_summary.v1", :inherit}
      }
    }
  end
end
