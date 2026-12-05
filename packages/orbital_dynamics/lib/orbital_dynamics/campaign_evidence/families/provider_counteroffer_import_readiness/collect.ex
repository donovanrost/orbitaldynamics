defmodule OrbitalDynamics.CampaignEvidence.Families.ProviderCounterofferImportReadiness.Collect do
  @moduledoc """
  Provider counteroffer import readiness summaries (planner only).
  """

  alias OrbitalDynamics.CampaignEvidence.Families.Collect

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    keys = Collect.keys(["provider_counteroffer_import_readiness_summary"])

    %{planner: %{keys: keys}}
  end
end
