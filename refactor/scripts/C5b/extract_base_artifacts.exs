# Run from packages/orbital_dynamics: mix run ../../refactor/scripts/C5b/extract_base_artifacts.exs
# Writes the (<= 5, evenly spaced) base artifacts the C2 equivalence corpus uses for every C5b
# spec to orbital_planning's test fixtures, so the equivalence tests run in the producer package.
alias Orbital.Artifact.Spec.Equivalence

specs = ~w(
  OrbitalDynamics.Timeline.OperationalTimelineReportSpec OrbitalDynamics.Timeline.ActivityApprovalStateSpec
  OrbitalDynamics.Timeline.ActivityLifecycleStateSpec OrbitalDynamics.Timeline.ActivityStatusStateSpec
  OrbitalDynamics.Timeline.ActivityPreconditionSummarySpec OrbitalDynamics.Timeline.ActivityStateSpec
  OrbitalDynamics.Timeline.DependencyImpactSummarySpec OrbitalDynamics.Timeline.IntegrityReportSpec
  OrbitalDynamics.Timeline.DiffReportSpec OrbitalDynamics.Timeline.DiffSummarySpec
  OrbitalDynamics.Timeline.LifecycleStateSummarySpec OrbitalDynamics.Timeline.PreservationReportSpec
  OrbitalDynamics.Timeline.PreservationStatusSpec OrbitalDynamics.Timeline.PublicationSummarySpec
  OrbitalDynamics.Timeline.RevisionSpec OrbitalDynamics.Timeline.TransitionApplicationReportSpec
  OrbitalDynamics.Timeline.TransitionApplicationSummarySpec OrbitalDynamics.Policy.ApprovalRequirementSpec
  OrbitalDynamics.Policy.PolicyDecisionSpec OrbitalDynamics.AuthorityContext.ContextSpec
  OrbitalDynamics.ManeuverReview.RecommendationSpec OrbitalDynamics.ManeuverReview.ReportSpec
  OrbitalDynamics.Activity.PlannedActivitySpec OrbitalDynamics.ActivityTemplateCatalog.TemplateSpec
)

sample = fn list, n ->
  if length(list) <= n do
    list
  else
    step = length(list) / n
    for i <- 0..(n - 1), do: Enum.at(list, trunc(i * step))
  end
end

dir = "../orbital_planning/test/fixtures/base_artifacts"
File.mkdir_p!(dir)

for name <- specs do
  spec = Module.concat([name])
  contract = spec.__spec__().contract
  found = Equivalence.find_artifacts("study_results", &Equivalence.matches?(&1, spec))
  File.write!(Path.join(dir, contract <> ".json"), JSON.encode!(sample.(found, 5)))
  IO.puts("#{contract}: #{length(sample.(found, 5))}")
end
