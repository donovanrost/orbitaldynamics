#!/bin/sh
# C5f: generate the raw spec modules from the exported schemas + /tmp/c5f/<contract>.json
# (registry entry dumps, see refactor/scripts/C2/dump_contract.exs).
set -e
cd "$(dirname "$0")/../../.."
P=packages/orbital_dynamics/lib/orbital_dynamics/contracts
C=refactor/scripts/C2
gen() { # contract module dirname
  python3 -I $C/schema_to_spec.py --contract /tmp/c5f/$1.json --schema packages/orbital_dynamics/schemas/$1.schema.json --module "$2" --out "$P/$3" >/dev/null
}
gen branch_comparison_report.v1 OrbitalDynamics.CampaignPlanner.BranchComparisonReportSpec branch_comparison_report_spec
gen campaign_plan_search_trace.v1 OrbitalDynamics.CampaignPlanner.PlanSearchTraceSpec campaign_plan_search_trace_spec
gen campaign_repair.v2 OrbitalDynamics.CampaignPlanner.CampaignRepairSpec campaign_repair_spec
gen campaign_request_lint.v1 OrbitalDynamics.CampaignPlanner.RequestLintSpec campaign_request_lint_spec
gen campaign_strategy.v3 OrbitalDynamics.CampaignPlanner.CampaignStrategySpec campaign_strategy_spec
gen constraint_report.v1 OrbitalDynamics.CampaignPlanner.ConstraintReportSpec constraint_report_spec
gen objective_satisfaction_report.v1 OrbitalDynamics.CampaignPlanner.ObjectiveSatisfactionReportSpec objective_satisfaction_report_spec
gen objective_tradeoff_report.v1 OrbitalDynamics.CampaignPlanner.ObjectiveTradeoffReportSpec objective_tradeoff_report_spec
gen optimizer_contract.v1 OrbitalDynamics.CampaignPlanner.OptimizerContractSpec optimizer_contract_spec
gen quality_gate_report.v1 OrbitalDynamics.CampaignPlanner.QualityGateReportSpec quality_gate_report_spec
gen score_term_report.v1 OrbitalDynamics.CampaignPlanner.ScoreTermReportSpec score_term_report_spec
gen strategy_branch.v1 OrbitalDynamics.CampaignPlanner.StrategyBranchSpec strategy_branch_spec
