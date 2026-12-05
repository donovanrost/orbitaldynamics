defmodule OrbitalDynamics.CampaignEvidence.Families.OperatorReviewPackage.Collect do
  @moduledoc """
  The `operator_review_package` artifacts of a mission state or prior plan (planner only; a prior plan holds the
  canonical key directly).
  """

  alias OrbitalDynamics.CampaignEvidence.Families.Collect

  @doc "The collect declaration of the family (see `OrbitalDynamics.CampaignEvidence.Families.Collect`)."
  def declaration do
    keys = Collect.keys(["operator_review_package"])

    %{
      planner: %{
        prior_lists: true,
        keys: keys,
        order: :key_major,
        prior_direct: ["operator_review_package"]
      }
    }
  end
end
