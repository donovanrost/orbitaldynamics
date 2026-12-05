defmodule OrbitalDynamics.CampaignEvidence.Families.Summary do
  @moduledoc """
  The summary stage's registry: the summary of the reports a family collected for a candidate
  refresh. Declarations live in `Families.<Family>.Summary.declaration/0` (with the readers
  they name); the engine is `Orbital.Lineage.Summary`.
  """

  alias Orbital.Lineage.Summary

  @families %{
    contact_allocation: OrbitalDynamics.CampaignEvidence.Families.ContactAllocation.Summary,
    link_capacity: OrbitalDynamics.CampaignEvidence.Families.LinkCapacity.Summary
  }

  @doc "The summary of the collected `sources` (`[{path, report}]`) of `family`, `nil` without any."
  @spec report_input_summary(atom(), [{String.t(), map()}]) :: map() | nil
  def report_input_summary(family, sources) do
    declaration = @families |> Map.fetch!(family) |> then(& &1.declaration())
    Summary.build(sources, declaration)
  end
end
