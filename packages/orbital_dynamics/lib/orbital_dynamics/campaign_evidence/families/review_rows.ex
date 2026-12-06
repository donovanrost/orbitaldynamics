defmodule OrbitalDynamics.CampaignEvidence.Families.ReviewRows do
  @moduledoc """
  The review-rows stage's registry: the operator review rows of a family's report. Specs and
  the walks over a report's rows live in `Families.<Family>.ReviewRows`; `Orbital.Lineage.Rows`
  builds the rows. The other operator review row builders are `OperatorReview.*` modules that
  call `OperatorReview.RowSupport`; they join this registry as they become declarations.
  """

  @families %{
    contact_allocation: OrbitalDynamics.CampaignEvidence.Families.ContactAllocation.ReviewRows,
    link_capacity: OrbitalDynamics.CampaignEvidence.Families.LinkCapacity.ReviewRows
  }

  @doc """
  The `operator_review_package.v2` of a `source` artifact of `family`; `builder` names the
  package function of the family's module (a family builds packages from several artifacts).
  """
  @spec package(atom(), atom(), map()) :: map()
  def package(family, builder, source),
    do: apply(Map.fetch!(@families, family), builder, [source])

  @doc "The families that declare review rows."
  @spec families() :: [atom()]
  def families, do: @families |> Map.keys() |> Enum.sort()
end
