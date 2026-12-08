defmodule Orbital.Replanning.ArtifactSpec.OperatorReviewEquivalenceTest do
  @moduledoc """
  Equivalence of the C5g specs (operator review package, scheduler handoff manifest,
  operational readiness and quality gates, execution report, strategy recommendation, timeline
  feedback report) with the hand-written contracts they replaced.

  * The derived JSON Schema equals the checked-in `schemas/<name>.schema.json`.
  * The spec validator agrees with the recorded outcomes of the old validator
    (`test/fixtures/equivalence/<name>.json`) on every real artifact in `study_results/` and on
    a generated mutation corpus. Tightening on mutations is allowed; see `refactor/SPEC_GUIDE.md`.
  """

  use ExUnit.Case, async: true

  # the scheduler handoff manifest and operator review package corpora hold ~15,000 mutations each
  @moduletag timeout: 900_000

  alias Orbital.Artifact.Spec.Equivalence

  alias Orbital.Review.HandoffManifest.ManifestSpec

  alias Orbital.Replanning.StrategyRecommendationSpec

  alias Orbital.Campaign.OperationalReadiness.{
    ExecutionBoundarySummarySpec,
    GateSummarySpec,
    ImportEligibilitySummarySpec,
    QualityGateImportReadinessSummarySpec,
    QualityGateOperatorTrainingSummarySpec,
    QualityGateSchemaValidationSummarySpec,
    QualityGateSummarySpec,
    QualityGateUnavailableResourceSummarySpec
  }

  alias Orbital.{
    Campaign.OperatorReview.ExecutionReportSpec,
    Replanning.OperatorReview.PackageSpec
  }

  import Orbital.Artifact.TestHelpers

  @fixtures Path.expand("../../../fixtures/equivalence", __DIR__)
  @study_results Path.expand("../../../../study_results", __DIR__)
  @schemas Path.expand("../../../../schemas", __DIR__)

  @allow [{:new_stricter, ~r/^(?!base:)/}]

  @specs [
    {"scheduler_handoff_manifest.v2", ManifestSpec},
    {"execution_report.v1", ExecutionReportSpec},
    {"operational_execution_boundary_summary.v2", ExecutionBoundarySummarySpec},
    {"operational_import_eligibility_summary.v2", ImportEligibilitySummarySpec},
    {"operational_quality_gate_import_readiness_summary.v2",
     QualityGateImportReadinessSummarySpec},
    {"operational_quality_gate_operator_training_summary.v2",
     QualityGateOperatorTrainingSummarySpec},
    {"operational_quality_gate_schema_validation_summary.v2",
     QualityGateSchemaValidationSummarySpec},
    {"operational_quality_gate_summary.v2", QualityGateSummarySpec},
    {"operational_quality_gate_unavailable_resource_summary.v2",
     QualityGateUnavailableResourceSummarySpec},
    {"operational_readiness_gate_summary.v2", GateSummarySpec},
    {"operational_readiness_report.v2", Orbital.Campaign.OperationalReadiness.ReportSpec},
    {"operator_review_package.v2", PackageSpec},
    {"strategy_recommendation.v2", StrategyRecommendationSpec},
    {"timeline_feedback_report.v2", Orbital.Replanning.TimelineFeedback.ReportSpec}
  ]

  for {name, spec} <- @specs do
    test "#{name}: derived schema equals the checked-in schema file" do
      name = unquote(name)
      {:ok, derived} = Orbital.Artifact.JsonExport.json_schema(name)
      expected = @schemas |> Path.join("#{name}.schema.json") |> File.read!() |> JSON.decode!()

      assert Equivalence.schema_diff(expected, derived |> JSON.encode!() |> JSON.decode!()) == []
    end

    test "#{name}: the aggregate catalogue resolves to the spec" do
      assert {:ok, unquote(spec), _contract} = Orbital.Artifact.Catalog.fetch(unquote(name))
    end

    test "#{name}: validator agrees with the recorded old validator" do
      name = unquote(name)
      spec = unquote(spec)
      artifacts = Equivalence.find_artifacts(@study_results, &Equivalence.matches?(&1, spec))
      assert artifacts != []

      corpus = Equivalence.corpus(spec, artifacts)
      new = Equivalence.outcomes(corpus, Equivalence.contract_issues(spec, name))
      old = @fixtures |> Path.join("#{name}.json") |> Equivalence.read_snapshot!()

      report = Equivalence.compare(old, new, allow: @allow)

      assert report.unexpected == [], inspect(Enum.take(report.unexpected, 5), limit: 8)
      assert report.total > length(artifacts)

      for {label, outcome} <- new, String.starts_with?(label, "base:") do
        assert outcome["accept"] == old[label]["accept"],
               "real artifact #{label} changed outcome: #{inspect(outcome["issues"])}"
      end

      if Enum.any?(artifacts, &valid_artifact?(&1, contract: name)),
        do: assert_valid_artifact(Enum.find(artifacts, &valid_artifact?(&1, contract: name)))
    end
  end
end
