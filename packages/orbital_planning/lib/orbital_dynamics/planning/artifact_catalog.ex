defmodule OrbitalDynamics.Planning.ArtifactCatalog do
  @moduledoc """
  Artifact catalogue of orbital_planning: the contract modules this package owns.

  Registered under `:artifact_catalogs` in the package's `mix.exs`; see
  `Orbital.Artifact.Catalog`.
  """

  @behaviour Orbital.Artifact.Catalog

  @impl true
  def contract_modules do
    [
      OrbitalDynamics.ActivityTemplateCatalog.Contract,
      OrbitalDynamics.Communications.DownlinkLinkBudget.Contract,
      OrbitalDynamics.ResourceFilter.ReportSpec,
      OrbitalDynamics.ResourceFilter.SummarySpec,
      OrbitalDynamics.ResourceProjection.FlowSummarySpec,
      OrbitalDynamics.ResourceProjection.ReportSpec,
      OrbitalDynamics.ResourceStateTrace.TraceSpec,
      OrbitalDynamics.ResourceSummary.ReportSpec,
      OrbitalDynamics.SubsystemModel.CapabilitySpec
    ]
  end
end
