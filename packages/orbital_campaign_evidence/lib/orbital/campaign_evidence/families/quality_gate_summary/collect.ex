defmodule Orbital.CampaignEvidence.Families.QualityGateSummary.Collect do
  @moduledoc """
  The operational quality gate summaries of a mission state or prior plan (planner only; the
  candidate refresh request preserves them as `QualityGate` reports).
  """

  alias Orbital.CampaignEvidence.Families.QualityGate

  @doc "The collect declaration of the family (see `Orbital.CampaignEvidence.Families.Collect`)."
  def declaration,
    do: %{
      planner: %{
        prior_lists: true,
        keys: Orbital.CampaignEvidence.Families.QualityGate.Collect.summary_keys()
      }
    }
end
