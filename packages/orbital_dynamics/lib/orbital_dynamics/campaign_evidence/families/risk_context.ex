defmodule OrbitalDynamics.CampaignEvidence.Families.RiskContext do
  @moduledoc """
  The risk-context stage's registry: the recommendation context each family's risk rows
  contribute. Declarations live in `Families.<Family>.RiskContext.declaration/0`; the engine is
  `Orbital.Lineage.Context`.
  """

  alias Orbital.Lineage.Context

  @families %{
    contact_allocation: OrbitalDynamics.CampaignEvidence.Families.ContactAllocation.RiskContext,
    link_capacity: OrbitalDynamics.CampaignEvidence.Families.LinkCapacity.RiskContext
  }

  @doc "The context keys `family` can contribute."
  def context_keys(family), do: family |> declaration() |> Context.context_keys()

  @doc "The context `family` contributes for the `risks` of a recommendation."
  def context(family, risks), do: family |> declaration() |> Context.context(risks)

  defp declaration(family), do: @families |> Map.fetch!(family) |> then(& &1.declaration())
end
