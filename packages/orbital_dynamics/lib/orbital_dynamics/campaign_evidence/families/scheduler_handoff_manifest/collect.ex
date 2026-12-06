defmodule OrbitalDynamics.CampaignEvidence.Families.SchedulerHandoffManifest.Collect do
  @moduledoc """
  The `scheduler_handoff_manifest` artifacts of a mission state or prior plan (planner only; a prior plan holds the
  canonical key directly).
  """

  alias OrbitalDynamics.CampaignEvidence.Families.Collect

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    keys = Collect.keys(["scheduler_handoff_manifest"])

    %{
      planner: %{
        prior_lists: true,
        keys: keys,
        order: :key_major,
        prior_direct: ["scheduler_handoff_manifest"]
      }
    }
  end
end
