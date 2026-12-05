#!/usr/bin/env python3 -I
"""C5f: append the transitional `semantic_checks/2` bridge to each root spec."""
import os
LIB = "packages/orbital_dynamics/lib/orbital_dynamics/contracts"
C = "OrbitalDynamics.Contracts."
B = {
 "branch_comparison_report_spec/branch_comparison_report_spec.ex": C + "BranchComparisonReportContracts.validate([], path, artifact)",
 "campaign_plan_search_trace_spec/plan_search_trace_spec.ex": C + "CampaignPlanSearchContracts.validate_trace([], path, artifact, [])",
 "campaign_repair_spec/campaign_repair_spec.ex": C + "CampaignArtifactValidation.validate_repair([], artifact)",
 "campaign_request_lint_spec/request_lint_spec.ex": C + "LintContracts.validate_campaign_request([], path, artifact)",
 "campaign_strategy_spec/campaign_strategy_spec.ex": C + "CampaignArtifactValidation.validate_strategy([], artifact)",
 "constraint_report_spec/constraint_report_spec.ex": C + "ConstraintReportContracts.validate([], path, artifact)",
 "objective_satisfaction_report_spec/objective_satisfaction_report_spec.ex": C + "CampaignObjectiveReportContracts.validate_objective_satisfaction_report([], path, artifact)",
 "objective_tradeoff_report_spec/objective_tradeoff_report_spec.ex": C + "CampaignObjectiveReportContracts.validate_objective_tradeoff_report([], path, artifact)",
 "optimizer_contract_spec/optimizer_contract_spec.ex": C + "OptimizerContractContracts.validate([], path, artifact)",
 "quality_gate_report_spec/quality_gate_report_spec.ex": C + "OperationalReadinessValidation.validate_quality_gate_report([], path, artifact)",
 "score_term_report_spec/score_term_report_spec.ex": C + "CampaignObjectiveReportContracts.validate_score_term_report([], path, artifact)",
 "strategy_branch_spec/strategy_branch_spec.ex": C + "CampaignArtifactValidation.validate_branch([], path, artifact)",
}
for rel, expr in B.items():
    p = os.path.join(LIB, rel)
    t = open(p).read()
    if "semantic_checks" in t: continue
    body = t.rstrip()
    assert body.endswith("end"), p
    body = body[:-3].rstrip() + '''

  # Transitional bridge (SPEC_GUIDE, "Bridging"): cross-field and replay checks stay in the
  # hand-written validator; primitive field checks are derived above and run first.
  def semantic_checks(artifact, path),
    do: %s
end
''' % expr
    open(p, "w").write(body)
