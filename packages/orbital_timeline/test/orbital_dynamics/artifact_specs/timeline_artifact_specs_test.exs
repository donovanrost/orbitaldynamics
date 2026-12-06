defmodule OrbitalDynamics.TimelineArtifactSpecsTest do
  @moduledoc """
  Contract tests of the timeline specs (C5b, split by F7),
  in their producer package.

  * Real artifacts validate through the aggregate catalogue (`assert_valid_artifact/2`).
  * The spec validator agrees with the recorded outcomes of the hand-written validator it
    replaced (C2 equivalence harness, see `refactor/SPEC_GUIDE.md`). Tightening is allowed
    for mutations only; every real artifact must stay valid.

  Base artifacts: `test/fixtures/base_artifacts/<contract>.json` (the evenly spaced sample of
  the study results the corpus was recorded with), snapshots: `test/fixtures/equivalence`.
  """

  use ExUnit.Case, async: true

  import Orbital.Artifact.TestHelpers

  alias Orbital.Artifact.Spec.Equivalence

  @fixtures Path.expand("../../fixtures", __DIR__)
  @allow [{:new_stricter, ~r/^(?!base:)/}]

  @specs %{
    "operational_timeline_report.v2" => OrbitalDynamics.Timeline.OperationalTimelineReportSpec,
    "timeline_activity_approval_state.v1" => OrbitalDynamics.Timeline.ActivityApprovalStateSpec,
    "timeline_activity_lifecycle_state.v2" => OrbitalDynamics.Timeline.ActivityLifecycleStateSpec,
    "timeline_activity_precondition_summary.v1" =>
      OrbitalDynamics.Timeline.ActivityPreconditionSummarySpec,
    "timeline_activity_state.v2" => OrbitalDynamics.Timeline.ActivityStateSpec,
    "timeline_activity_status_state.v1" => OrbitalDynamics.Timeline.ActivityStatusStateSpec,
    "timeline_dependency_impact_summary.v2" =>
      OrbitalDynamics.Timeline.DependencyImpactSummarySpec,
    "timeline_diff_report.v2" => OrbitalDynamics.Timeline.DiffReportSpec,
    "timeline_diff_summary.v1" => OrbitalDynamics.Timeline.DiffSummarySpec,
    "timeline_integrity_report.v2" => OrbitalDynamics.Timeline.IntegrityReportSpec,
    "timeline_lifecycle_state_summary.v1" => OrbitalDynamics.Timeline.LifecycleStateSummarySpec,
    "timeline_preservation_report.v1" => OrbitalDynamics.Timeline.PreservationReportSpec,
    "timeline_preservation_status.v1" => OrbitalDynamics.Timeline.PreservationStatusSpec,
    "timeline_publication_summary.v2" => OrbitalDynamics.Timeline.PublicationSummarySpec,
    "timeline_revision.v1" => OrbitalDynamics.Timeline.RevisionSpec,
    "timeline_transition_application_report.v2" =>
      OrbitalDynamics.Timeline.TransitionApplicationReportSpec,
    "timeline_transition_application_summary.v2" =>
      OrbitalDynamics.Timeline.TransitionApplicationSummarySpec
  }

  defp base_artifacts(name),
    do: @fixtures |> Path.join("base_artifacts/#{name}.json") |> File.read!() |> JSON.decode!()

  for {name, spec} <- @specs do
    test "#{name}: real artifacts validate through the catalogue and the spec" do
      name = unquote(name)
      spec = unquote(spec)
      artifacts = base_artifacts(name)
      assert artifacts != []

      # Some study fixtures are deliberately malformed; the resolver must agree either way.
      for artifact <- artifacts do
        assert valid_artifact?(artifact, contract: name) == (spec.issues(artifact, "$") == [])
      end
    end

    test "#{name}: validator agrees with the recorded hand-written validator" do
      name = unquote(name)
      spec = unquote(spec)
      artifacts = base_artifacts(name)

      corpus = Equivalence.corpus(spec, artifacts)
      new = Equivalence.outcomes(corpus, Equivalence.contract_issues(spec, name))
      old = @fixtures |> Path.join("equivalence/#{name}.json") |> Equivalence.read_snapshot!()
      report = Equivalence.compare(old, new, allow: @allow)

      assert report.unexpected == [], inspect(Enum.take(report.unexpected, 5), limit: 8)
      assert report.total > length(artifacts)

      for {label, outcome} <- new, String.starts_with?(label, "base:") do
        assert outcome["accept"] ==
                 old[label]["accept"],
               "real artifact #{label} changed verdict: #{inspect(outcome["issues"])}"
      end
    end
  end
end
