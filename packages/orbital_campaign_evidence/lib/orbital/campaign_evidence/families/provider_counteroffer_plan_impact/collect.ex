defmodule Orbital.CampaignEvidence.Families.ProviderCounterofferPlanImpact.Collect do
  @moduledoc """
  Provider counteroffer plan impact summaries (planner only).
  """

  alias Orbital.CampaignEvidence.Families.Collect

  @doc "The collect declaration of the family (see `Orbital.CampaignEvidence.Families.Collect`)."
  def declaration do
    keys = Collect.keys(["provider_counteroffer_plan_impact_summary"])

    %{planner: %{keys: keys}}
  end
end
