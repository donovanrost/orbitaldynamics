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
      OrbitalDynamics.Activity.PlannedActivitySpec,
      OrbitalDynamics.ActivityTemplateCatalog.TemplateSpec,
      OrbitalDynamics.AuthorityContext.ContextSpec,
      OrbitalDynamics.Communications.DownlinkLinkBudget.Contract,
      OrbitalDynamics.ManeuverReview.RecommendationSpec,
      OrbitalDynamics.ManeuverReview.ReportSpec,
      OrbitalDynamics.Policy.ApprovalRequirementSpec,
      OrbitalDynamics.Policy.PolicyDecisionSpec,
      OrbitalDynamics.ResourceFilter.ReportSpec,
      OrbitalDynamics.ResourceFilter.SummarySpec,
      OrbitalDynamics.ResourceProjection.FlowSummarySpec,
      OrbitalDynamics.ResourceProjection.ReportSpec,
      OrbitalDynamics.ResourceStateTrace.TraceSpec,
      OrbitalDynamics.ResourceSummary.ReportSpec,
      OrbitalDynamics.SubsystemModel.CapabilitySpec,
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
