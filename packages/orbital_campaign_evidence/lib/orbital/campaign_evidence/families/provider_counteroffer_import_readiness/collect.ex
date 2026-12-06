defmodule Orbital.CampaignEvidence.Families.ProviderCounterofferImportReadiness.Collect do
  @moduledoc """
  Provider counteroffer import readiness summaries (planner only).
  """

  alias Orbital.CampaignEvidence.Families.Collect

  @doc "The collect declaration of the family (see `Orbital.CampaignEvidence.Families.Collect`)."
  def declaration do
    keys = Collect.keys(["provider_counteroffer_import_readiness_summary"])

    %{planner: %{keys: keys}}
  end
end
