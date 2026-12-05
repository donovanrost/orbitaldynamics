#!/bin/sh
# C5f: record the OLD validators' outcomes (run BEFORE cutting the registry entries).
set -e
cd "$(dirname "$0")/../../../packages/orbital_dynamics"
REV=${1:-HEAD}
D=packages/orbital_dynamics/lib/orbital_dynamics/contracts
rec() {
  [ -f "test/fixtures/equivalence/$1.json" ] && [ -z "$FORCE" ] && return 0
  mix run ../../refactor/scripts/C5f/record_snapshot.exs "$1" "$2" "$REV" "$D/$3" "OrbitalDynamics.Contracts.$4"; }
rec campaign_plan_search_trace.v1 OrbitalDynamics.CampaignPlanner.PlanSearchTraceSpec campaign_registry_contracts.ex CampaignRegistryContracts
rec campaign_repair.v2 OrbitalDynamics.CampaignPlanner.CampaignRepairSpec campaign_registry_contracts.ex CampaignRegistryContracts
rec campaign_strategy.v3 OrbitalDynamics.CampaignPlanner.CampaignStrategySpec campaign_registry_contracts.ex CampaignRegistryContracts
rec strategy_branch.v1 OrbitalDynamics.CampaignPlanner.StrategyBranchSpec campaign_registry_contracts.ex CampaignRegistryContracts
rec branch_comparison_report.v1 OrbitalDynamics.CampaignPlanner.BranchComparisonReportSpec optimization_registry_contracts.ex OptimizationRegistryContracts
rec constraint_report.v1 OrbitalDynamics.CampaignPlanner.ConstraintReportSpec optimization_registry_contracts.ex OptimizationRegistryContracts
rec optimizer_contract.v1 OrbitalDynamics.CampaignPlanner.OptimizerContractSpec optimization_registry_contracts.ex OptimizationRegistryContracts
rec score_term_report.v1 OrbitalDynamics.CampaignPlanner.ScoreTermReportSpec optimization_registry_contracts.ex OptimizationRegistryContracts
rec objective_satisfaction_report.v1 OrbitalDynamics.CampaignPlanner.ObjectiveSatisfactionReportSpec objective_analysis_registry_contracts.ex ObjectiveAnalysisRegistryContracts
rec objective_tradeoff_report.v1 OrbitalDynamics.CampaignPlanner.ObjectiveTradeoffReportSpec objective_analysis_registry_contracts.ex ObjectiveAnalysisRegistryContracts
rec campaign_request_lint.v1 OrbitalDynamics.CampaignPlanner.RequestLintSpec lint_registry_contracts.ex LintRegistryContracts
rec quality_gate_report.v1 OrbitalDynamics.CampaignPlanner.QualityGateReportSpec quality_gate_registry_contracts.ex QualityGateRegistryContracts
