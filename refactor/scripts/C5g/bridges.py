#!/usr/bin/env python3 -I
"""C5g: append the transitional `semantic_checks/2` bridge to each root spec (SPEC_GUIDE Bridging)."""
import os, re
LIB = "packages/orbital_dynamics/lib/orbital_dynamics/contracts"
C = "OrbitalDynamics.Contracts."
RV = C + "OperationalReadinessValidation."
B = {
 "cadence_import_manifest": C + "CadenceImportValidation.validate_manifest_semantics([], path, artifact)",
 "operator_review_package": C + "OperatorReviewValidation.validate_package_semantics([], path, artifact)",
 "strategy_recommendation": C + "CampaignArtifactValidation.validate_recommendation([], path, artifact)",
 "timeline_feedback_report": C + "TimelineFeedbackReportValidation.validate_semantics([], path, artifact)",
 "operational_readiness_report": RV + "validate_operational_readiness_report([], path, artifact)",
 "operational_import_eligibility_summary": RV + "validate_operational_import_eligibility_summary([], path, artifact)",
 "operational_readiness_gate_summary": RV + "validate_operational_readiness_gate_summary([], path, artifact)",
 "operational_execution_boundary_summary": RV + "validate_operational_execution_boundary_summary([], path, artifact)",
 "operational_quality_gate_summary": RV + "validate_operational_quality_gate_summary([], path, artifact)",
 "operational_quality_gate_unavailable_resource_summary": RV + "validate_operational_quality_gate_unavailable_resource_summary([], path, artifact)",
 "operational_quality_gate_operator_training_summary": RV + "validate_operational_quality_gate_operator_training_summary([], path, artifact)",
 "operational_quality_gate_schema_validation_summary": RV + "validate_operational_quality_gate_schema_validation_summary([], path, artifact)",
 "operational_quality_gate_import_readiness_summary": RV + "validate_operational_quality_gate_import_readiness_summary([], path, artifact)",
}
for name, expr in B.items():
    d = os.path.join(LIB, name + "_spec")
    root = next(os.path.join(d, f) for f in os.listdir(d)
                if f.endswith("_spec.ex") and ('contract: "%s.v1"' % name) in open(os.path.join(d, f)).read())
    t = open(root).read()
    if "semantic_checks" in t: continue
    body = t.rstrip()[:-3].rstrip()
    body += '''

  # Transitional bridge (SPEC_GUIDE, "Bridging"): the cross-field and replay checks still live in
  # the hand-written validator. Primitive field checks are derived above and run first, so this
  # only runs on artifacts that pass them.
  def semantic_checks(artifact, path),
    do: %s
end
''' % expr
    open(root, "w").write(body)
