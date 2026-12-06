defmodule OrbitalDynamics.Timeline.ArtifactCatalog do
  @moduledoc """
  Artifact catalogue of orbital_timeline: the contract modules this package owns.

  Registered under `:artifact_catalogs` in the package's `mix.exs`; see
  `Orbital.Artifact.Catalog`.
  """

  @behaviour Orbital.Artifact.Catalog

  @impl true
  def contract_modules do
    [
      OrbitalDynamics.Timeline.ActivityApprovalStateSpec,
      OrbitalDynamics.Timeline.ActivityLifecycleStateSpec,
      OrbitalDynamics.Timeline.ActivityPreconditionSummarySpec,
      OrbitalDynamics.Timeline.ActivityStateSpec,
      OrbitalDynamics.Timeline.ActivityStatusStateSpec,
      OrbitalDynamics.Timeline.DependencyImpactSummarySpec,
      OrbitalDynamics.Timeline.DiffReportSpec,
      OrbitalDynamics.Timeline.DiffSummarySpec,
      OrbitalDynamics.Timeline.IntegrityReportSpec,
      OrbitalDynamics.Timeline.LifecycleStateSummarySpec,
      OrbitalDynamics.Timeline.OperationalTimelineReportSpec,
      OrbitalDynamics.Timeline.PreservationReportSpec,
      OrbitalDynamics.Timeline.PreservationStatusSpec,
      OrbitalDynamics.Timeline.PublicationSummarySpec,
      OrbitalDynamics.Timeline.RevisionSpec,
      OrbitalDynamics.Timeline.TransitionApplicationReportSpec,
      OrbitalDynamics.Timeline.TransitionApplicationSummarySpec
    ]
  end
end
