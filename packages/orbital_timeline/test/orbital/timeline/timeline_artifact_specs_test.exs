defmodule Orbital.Timeline.TimelineArtifactSpecsTest do
  @moduledoc """
  Contract tests of the timeline specs (C5b, split by F7),
  in their producer package.

  * Real artifacts validate through the aggregate catalogue (`assert_valid_artifact/2`).
  * Every single-field breakage of a real artifact is rejected
    (`Orbital.Artifact.Spec.Mutations`).

  Real artifacts: `test/fixtures/base_artifacts/<contract>.json` (an evenly spaced sample of
  the study results).
  """

  use ExUnit.Case, async: true

  import Orbital.Artifact.TestHelpers

  alias Orbital.Artifact.Spec.Mutations

  @fixtures Path.expand("../../fixtures", __DIR__)

  @specs %{
    "operational_timeline_report.v2" => Orbital.Timeline.OperationalTimelineReportSpec,
    "timeline_activity_approval_state.v1" => Orbital.Timeline.ActivityApprovalStateSpec,
    "timeline_activity_lifecycle_state.v2" => Orbital.Timeline.ActivityLifecycleStateSpec,
    "timeline_activity_precondition_summary.v1" =>
      Orbital.Timeline.ActivityPreconditionSummarySpec,
    "timeline_activity_state.v2" => Orbital.Timeline.ActivityStateSpec,
    "timeline_activity_status_state.v1" => Orbital.Timeline.ActivityStatusStateSpec,
    "timeline_dependency_impact_summary.v2" => Orbital.Timeline.DependencyImpactSummarySpec,
    "timeline_diff_report.v2" => Orbital.Timeline.DiffReportSpec,
    "timeline_diff_summary.v1" => Orbital.Timeline.DiffSummarySpec,
    "timeline_integrity_report.v2" => Orbital.Timeline.IntegrityReportSpec,
    "timeline_lifecycle_state_summary.v1" => Orbital.Timeline.LifecycleStateSummarySpec,
    "timeline_preservation_report.v1" => Orbital.Timeline.PreservationReportSpec,
    "timeline_preservation_status.v1" => Orbital.Timeline.PreservationStatusSpec,
    "timeline_publication_summary.v2" => Orbital.Timeline.PublicationSummarySpec,
    "timeline_revision.v1" => Orbital.Timeline.RevisionSpec,
    "timeline_transition_application_report.v2" =>
      Orbital.Timeline.TransitionApplicationReportSpec,
    "timeline_transition_application_summary.v2" =>
      Orbital.Timeline.TransitionApplicationSummarySpec
  }

  defp base_artifacts(name),
    do: @fixtures |> Path.join("base_artifacts/#{name}.json") |> File.read!() |> JSON.decode!()

  for {name, spec} <- @specs do
    test "#{name}: real artifacts validate through the catalogue and the spec" do
      name = unquote(name)
      spec = unquote(spec)
      artifacts = base_artifacts(name)
      assert Enum.any?(artifacts, &(spec.issues(&1, "$") == []))

      # Some study fixtures are deliberately malformed; the resolver must agree either way.
      for artifact <- artifacts do
        assert valid_artifact?(artifact, contract: name) == (spec.issues(artifact, "$") == [])
      end
    end

    test "#{name}: every single-field breakage of a real artifact is rejected" do
      spec = unquote(spec)
      result = Mutations.check(spec, base_artifacts(unquote(name)))
      assert result.survivors == [], inspect(Enum.take(result.survivors, 5), limit: 8)
      assert result.base != :none
      assert result.total > 0
    end
  end
end
