defmodule OrbitalDynamics.CampaignEvidence.Families.ContactIntentSummary.Collect do
  @moduledoc """
  Contact intent summaries (`contact_intent_summary.v2`), planner only (the candidate refresh
  request collects them with the contact intents).
  """

  alias OrbitalDynamics.CampaignEvidence.Families.Collect

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration,
    do: %{
      planner: %{
        prior_lists: true,
        keys: Collect.keys(["contact_intent_summary"]),
        order: :key_major
      }
    }
end
