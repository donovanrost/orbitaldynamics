defmodule Orbital.Timeline.ArtifactCatalog do
  @moduledoc """
  Artifact catalogue of orbital_timeline: the contract modules this package owns.

  Registered under `:artifact_catalogs` in the package's `mix.exs`; see
  `Orbital.Artifact.Catalog`.
  """

  @behaviour Orbital.Artifact.Catalog

  @impl true
  def contract_modules do
    [
      Orbital.Timeline.ActivityApprovalStateSpec,
      Orbital.Timeline.ActivityLifecycleStateSpec,
      Orbital.Timeline.ActivityPreconditionSummarySpec,
      Orbital.Timeline.ActivityStateSpec,
      Orbital.Timeline.ActivityStatusStateSpec,
      Orbital.Timeline.DependencyImpactSummarySpec,
      Orbital.Timeline.DiffReportSpec,
      Orbital.Timeline.DiffSummarySpec,
      Orbital.Timeline.IntegrityReportSpec,
      Orbital.Timeline.LifecycleStateSummarySpec,
      Orbital.Timeline.OperationalTimelineReportSpec,
      Orbital.Timeline.PreservationReportSpec,
      Orbital.Timeline.PreservationStatusSpec,
      Orbital.Timeline.PublicationSummarySpec,
      Orbital.Timeline.RevisionSpec,
      Orbital.Timeline.TransitionApplicationReportSpec,
      Orbital.Timeline.TransitionApplicationSummarySpec
    ]
  end
end
