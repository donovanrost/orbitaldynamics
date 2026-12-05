defmodule OrbitalDynamics.CampaignEvidence.Families.HandoffRows do
  @moduledoc """
  The handoff-rows stage's registry: the Cadence import manifest row of a family's review row.
  Specs live in `Families.<Family>.HandoffRows.spec/0`; the engine is `Orbital.Lineage.Rows`.
  """

  alias Orbital.Lineage.Rows

  alias OrbitalDynamics.CadenceImport.{
    ImportReadinessPolicy,
    ManifestMapNormalization,
    ProviderResultNormalization,
    ReviewRowMetadata
  }

  @families %{
    contact_allocation: OrbitalDynamics.CampaignEvidence.Families.ContactAllocation.HandoffRows,
    link_capacity: OrbitalDynamics.CampaignEvidence.Families.LinkCapacity.HandoffRows
  }

  @functions %{
    adapter_import_status: &ImportReadinessPolicy.adapter_import_status/2,
    provider_result_artifact_value: &ProviderResultNormalization.artifact_value/1,
    source_review_action: &ReviewRowMetadata.action/1
  }

  @doc "The manifest row of `family` for a review `row` at `rank`."
  @spec build(atom(), map(), pos_integer()) :: map()
  def build(family, row, rank) do
    spec = @families |> Map.fetch!(family) |> then(& &1.spec())

    Rows.build(
      Map.put(spec, :compact, &ManifestMapNormalization.compact/1),
      row,
      %{rank: rank, functions: @functions}
    )
  end
end
