defmodule Orbital.Resources.ArtifactCatalog do
  @moduledoc """
  Artifact catalogue of orbital_resources: the contract modules this package owns.

  Registered under `:artifact_catalogs` in the package's `mix.exs`; see
  `Orbital.Artifact.Catalog`.
  """

  @behaviour Orbital.Artifact.Catalog

  @impl true
  def contract_modules do
    [
      Orbital.Resources.ResourceFilter.ReportSpec,
      Orbital.Resources.ResourceFilter.SummarySpec,
      Orbital.Resources.ResourceProjection.FlowSummarySpec,
      Orbital.Resources.ResourceProjection.ReportSpec,
      Orbital.Resources.ResourceStateTrace.TraceSpec,
      Orbital.Resources.ResourceSummary.ReportSpec,
      Orbital.Resources.SubsystemModel.CapabilitySpec
    ]
  end
end
