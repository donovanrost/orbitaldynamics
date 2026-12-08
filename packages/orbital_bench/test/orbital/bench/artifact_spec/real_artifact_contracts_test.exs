defmodule Orbital.Bench.ArtifactSpec.RealArtifactContractsTest do
  @moduledoc """
  Contract tests of the specs whose real artifacts live in `study_results/`: the artifacts of
  the benchmark, validation, campaign planner and replanning reports that no producer package
  below orbital_bench can build.

  * The aggregate catalogue resolves each contract to its spec and agrees with it on every real
    artifact; at least one real artifact is valid.
  * Every single-field breakage of a real artifact is rejected
    (`Orbital.Artifact.Spec.Mutations`).
  """

  use ExUnit.Case, async: true

  import Orbital.Artifact.TestHelpers

  alias Orbital.Artifact.Spec.Mutations

  alias Orbital.{
    Replanning.BranchComparisonReportSpec,
    Replanning.CampaignRepairSpec,
    Replanning.CampaignStrategySpec,
    Campaign.Contracts.CampaignPlanSpec,
    Campaign.Planner.ConstraintReportSpec,
    Campaign.Planner.ObjectiveSatisfactionReportSpec,
    Campaign.Planner.ObjectiveTradeoffReportSpec,
    Campaign.Planner.OptimizerContractSpec,
    Campaign.Planner.QualityGateReportSpec,
    Campaign.Planner.RequestLintSpec,
    Campaign.Planner.ScoreTermReportSpec,
    Replanning.StrategyBranchSpec
  }

  @study_results Path.expand("../../../../study_results", __DIR__)

  # Contracts whose name also appears on registry rows that carry few of its fields.
  @heuristic ~w(manifest_field_reference.v1 study_benchmark.v1 schema_validation_report.v1
                schema_validation_batch_report.v1 schema_migration_report.v1
                validation_reference_fixture_report.v1 validation_reference_report.v1)

  @specs [
    {"manifest_field_reference.v1", Orbital.Studies.Manifest.FieldReferenceSpec},
    {"study_benchmark.v1", Orbital.Bench.Benchmark.Study.ReportSpec},
    {"schema_validation_report.v1", Orbital.Assurance.Validation.SchemaValidationReportSpec},
    {"schema_validation_batch_report.v1",
     Orbital.Assurance.Validation.SchemaValidationBatchReportSpec},
    {"schema_migration_report.v1", Orbital.Assurance.Validation.SchemaMigrationReportSpec},
    {"validation_reference_fixture_report.v1",
     Orbital.Assurance.Validation.ReferenceFixtureReportSpec},
    {"validation_reference_report.v1", Orbital.Assurance.Validation.ReferenceReportSpec},
    {"validation_check.v1", Orbital.Assurance.Validation.ReferenceCheckSpec},
    {"branch_comparison_report.v1", BranchComparisonReportSpec},
    {"campaign_plan.v2", CampaignPlanSpec},
    {"campaign_repair.v3", CampaignRepairSpec},
    {"campaign_request_lint.v1", RequestLintSpec},
    {"campaign_strategy.v4", CampaignStrategySpec},
    {"constraint_report.v1", ConstraintReportSpec},
    {"objective_satisfaction_report.v1", ObjectiveSatisfactionReportSpec},
    {"objective_tradeoff_report.v1", ObjectiveTradeoffReportSpec},
    {"optimizer_contract.v1", OptimizerContractSpec},
    {"quality_gate_report.v2", QualityGateReportSpec},
    {"score_term_report.v1", ScoreTermReportSpec},
    {"strategy_branch.v2", StrategyBranchSpec}
  ]

  # Maps that carry the contract name and most of its required fields; registry rows that only
  # name the contract do not. Repair and strategy artifacts carry `schema_version`, not
  # `schema_contract`; the plan is recognised by its planner; validation checks are the rows of
  # the reference reports (found below).
  defp matcher("campaign_repair.v3", _spec),
    do:
      &(is_map(&1) and &1["schema_version"] == 3 and is_list(&1["activities"]) and
          is_list(&1["deltas"]) and is_map(&1["realized_state_snapshot"]))

  defp matcher("campaign_strategy.v4", _spec),
    do:
      &(is_map(&1) and &1["schema_version"] == 4 and is_list(&1["branches"]) and
          is_map(&1["recommendation"]) and is_map(&1["strategy_policy"]))

  defp matcher("campaign_plan.v2", _spec),
    do: &(&1["planner"] == "campaign_planner.v1" and is_list(&1["ranked_timelines"]))

  defp matcher("validation_check.v1", _spec), do: fn _map -> false end

  defp matcher(name, spec) when name in @heuristic do
    required = for %{required: true, name: field} <- spec.__spec__().fields, do: field

    fn
      %{"schema_contract" => ^name} = map ->
        Enum.count(required, &Map.has_key?(map, &1)) * 2 >= length(required)

      _other ->
        false
    end
  end

  defp matcher(_name, spec), do: &Mutations.matches?(&1, spec)

  # Spec gaps found by the mutation check: the validator crashes on these wrong-typed or
  # missing values instead of reporting an error at the field (the public validation path
  # rescues the crash into a root-level rejection, so the artifact is still refused). Listed
  # so a new crash is a failure.
  @crashes %{
    "campaign_repair.v3" => [
      {"type", ~r/^type:\$\.activities\[0\]\.repair(\.replacement_ranking)?$/},
      {"drop", ~r/^drop:\$\.source_candidate_activities\[0\]\.id$/},
      {"type",
       ~r/^type:\$\.timeline_transition_application_report\.applications(\[0\]\.(source_timeline_diff|approval_transition|status_transition))?$/},
      {"type",
       ~r/^type:\$\.timeline_transition_application_report\.selected_activities\[0\]\.timeline_integrity_issue_types$/}
    ],
    "campaign_strategy.v4" => [
      {"type",
       ~r/^type:\$\.branches\[0\]\.(score_terms|approval_requirements\[0\]\.policy_decision)$/}
    ]
  }

  defp allow(name), do: Map.get(@crashes, name, [])

  setup_all do
    found =
      Mutations.find_artifacts_by(
        @study_results,
        Map.new(@specs, fn {name, spec} -> {name, matcher(name, spec)} end)
      )

    checks =
      for report <- found["validation_reference_report.v1"],
          check <- report["checks"],
          uniq: true,
          do: Map.put(check, "schema_contract", "validation_check.v1")

    # Whole-file artifacts, which carry no `schema_contract` of their own.
    files = %{
      "manifest_field_reference.v1" => ["manifest_field_reference.json"],
      "study_benchmark.v1" => ["study_benchmark.json", "nx_study_benchmark.json"]
    }

    whole = Map.new(files, fn {name, names} -> {name, Enum.map(names, &read_json!/1)} end)

    {:ok, artifacts: found |> Map.put("validation_check.v1", checks) |> Map.merge(whole)}
  end

  defp read_json!(file), do: @study_results |> Path.join(file) |> File.read!() |> JSON.decode!()

  for {name, spec} <- @specs do
    test "#{name}: the catalogue resolves the spec and agrees with it on real artifacts",
         %{artifacts: artifacts} do
      name = unquote(name)
      spec = unquote(spec)
      assert {:ok, ^spec, _contract} = Orbital.Artifact.Catalog.fetch(name)

      # Some study fixtures are deliberately malformed; the resolver must agree either way.
      real = Map.fetch!(artifacts, name)
      assert real != []

      for artifact <- real do
        assert valid_artifact?(artifact, contract: name) == (spec.issues(artifact, "$") == [])
      end

      assert Enum.any?(real, &valid_artifact?(&1, contract: name))
    end

    test "#{name}: every single-field breakage of a real artifact is rejected",
         %{artifacts: artifacts} do
      spec = unquote(spec)

      result =
        Mutations.check(spec, Map.fetch!(artifacts, unquote(name)), allow: allow(unquote(name)))

      assert result.survivors == [], inspect(Enum.take(result.survivors, 5), limit: 8)
      assert result.base != :none
      assert result.total > 0
    end
  end
end
