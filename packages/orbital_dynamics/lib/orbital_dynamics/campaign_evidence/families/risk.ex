defmodule OrbitalDynamics.CampaignEvidence.Families.Risk do
  @moduledoc """
  The risk stage's registry: the risk indicator rows each family's replay summary yields.
  Declarations live in `Families.<Family>.Risk.declaration/0`; the engine is `Orbital.Lineage.Risk`.
  """

  alias Orbital.Lineage.Risk

  @families %{
    contact_allocation: OrbitalDynamics.CampaignEvidence.Families.ContactAllocation.Risk,
    link_capacity: OrbitalDynamics.CampaignEvidence.Families.LinkCapacity.Risk
  }

  @doc """
  The risk rows of `family` for its replay summary. `names` restricts the result to the
  named row declarations (default all), in declaration order.
  """
  @spec rows(atom(), map(), [atom()] | :all) :: [map()]
  def rows(family, replay_summary, names \\ :all) do
    declaration = @families |> Map.fetch!(family) |> then(& &1.declaration())

    declaration =
      if names == :all,
        do: declaration,
        else: %{declaration | rows: Enum.filter(declaration.rows, &(&1[:name] in names))}

    Risk.rows(declaration, replay_summary)
  end
end
