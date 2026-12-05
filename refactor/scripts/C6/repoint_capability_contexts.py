#!/usr/bin/env python3 -I
"""C6: replace every *CapabilityContext reference with its producer.

Spec lazy sources {Ctx, :fun, []} become {Producer, :capabilities, [], :key} (or a producer
function); direct calls become producer calls. Usage: repoint_capability_contexts.py <repo root>
"""
import os, re, sys
root = sys.argv[1]
P = "OrbitalDynamics."
RF = P + "ResourceFilter"
OR = P + "OperationalReadiness"
CAP = lambda mod, key: (("src", mod, "capabilities", [], key), mod + ".capabilities()." + key)
# fun -> (spec source tuple text, direct-call expression)
M = {}
def cap(fun, mod, key, call=None):
    M[fun] = ("{%s, :capabilities, [], :%s}" % (mod, key),
              call or ("%s.capabilities().%s" % (mod, key)))
def own(fun, mod, newfun, args=""):
    M[fun] = ("{%s, :%s, [%s]}" % (mod, newfun, (":" + args) if args else ""),
              "%s.%s(%s)" % (mod, newfun, (":" + args) if args else ""))
def known(fun, mod, call):
    M[fun] = ("{%s, :capabilities, [], :known_limits}" % mod, call)
known("policy_model_limits", P + "Policy", P + "Policy.model_limits()")
known("timeline_report_model_limits", P + "Timeline", P + "Timeline.model_limits()")
own("timeline_feedback_report_model_limits", P + "Timeline.FeedbackVocabulary", "model_limits")
known("maneuver_review_report_model_limits", P + "ManeuverReview", P + "ManeuverReview.report_model_limits()")
own("maneuver_recommendation_model_limits", P + "ManeuverReview", "recommendation_model_limits")
known("resource_filter_report_model_limits", RF, RF + ".model_limits()")
for f, k in [("policy_fields", "resource_filter_policy_fields"), ("availability_aliases", "resource_availability_aliases"),
             ("degraded_aliases", "resource_degraded_aliases"), ("margin_aliases", "resource_margin_aliases"),
             ("power_margin_source_aliases", "resource_power_margin_source_aliases"),
             ("availability_true_tokens", "resource_availability_true_tokens"),
             ("availability_false_tokens", "resource_availability_false_tokens"),
             ("provider_direction_aliases", "provider_direction_aliases"),
             ("station_calendar_direction_aliases", "station_calendar_direction_aliases"),
             ("provider_result_map_value_keys", "provider_result_map_value_keys"),
             ("candidate_stable_identity_fields", "candidate_stable_identity_fields"),
             ("station_calendar_id_list_fields", "station_calendar_id_list_fields"),
             ("suppression_reasons", "suppression_reasons"), ("row_review_statuses", "row_review_statuses")]:
    cap("resource_filter_" + f, RF, k)
CC = P + "Communications.ContactContention"
known("contact_contention_report_model_limits", CC, CC + ".model_limits()")
SC = P + "Communications.StationCalendar"
known("station_calendar_report_model_limits", SC, SC + ".model_limits()")
own("station_calendar_report_model", SC, "report_model")
cap("station_calendar_provider_counteroffer_negotiation_states", SC, "provider_counteroffer_negotiation_states")
CA = P + "Communications.ContactAllocation"
M["contact_allocation_capabilities"] = (None, CA + ".capabilities()")
cap("contact_allocation_provider_reservation_request_statuses", CA, "provider_reservation_request_statuses")
known("contact_allocation_model_limits", CA, CA + ".model_limits()")
O = P + "OperatorReview"
known("operator_review_package_model_limits", O, O + ".model_limits()")
cap("operator_review_source_artifact_types", O, "source_artifact_types")
cap("operator_review_types", O, "review_types")
CI = P + "CadenceImport"
known("cadence_import_manifest_model_limits", CI, CI + ".model_limits()")
M["cadence_import_capability"] = (None, CI + ".capability()")
cap("cadence_import_supported_sources", CI, "supported_sources")
known("operational_readiness_model_limits", OR, OR + ".model_limits()")
for f, kind in [("operational_readiness_gate_summary", "gate_summary"),
                ("operational_execution_boundary_summary", "execution_boundary_summary"),
                ("operational_import_eligibility_summary", "import_eligibility_summary"),
                ("quality_gate_report", "quality_gate_report"), ("quality_gate_summary", "quality_gate_summary"),
                ("quality_gate_unavailable_resource_summary", "quality_gate_unavailable_resource_summary"),
                ("quality_gate_operator_training_summary", "quality_gate_operator_training_summary"),
                ("quality_gate_schema_validation_summary", "quality_gate_schema_validation_summary"),
                ("quality_gate_import_readiness_summary", "quality_gate_import_readiness_summary")]:
    own(f + "_model_limits", OR, "artifact_model_limits", kind)

M["cadence_import_manifest_scalar_count_fields"] = (None, "OrbitalDynamics.CadenceImport.manifest_scalar_count_fields()")
tuple_re = re.compile(r"\{\s*OrbitalDynamics\.Contracts\.\w+CapabilityContext,\s*:(\w+),\s*\[\]\s*\}")
call_re = re.compile(r"(?:OrbitalDynamics\.Contracts\.)?\b\w+CapabilityContext\.(\w+)\(\)")
changed = []
for pkg in ("orbital_dynamics", "orbital_planning"):
    for dp, _, fs in os.walk(f"{root}/packages/{pkg}/lib"):
        for f in fs:
            if not f.endswith(".ex") or f.endswith("capability_context.ex"): continue
            p = os.path.join(dp, f); s = open(p).read()
            if "CapabilityContext" not in s: continue
            def t(m):
                spec = M[m.group(1)][0]
                if spec is None: raise SystemExit(f"no tuple form {m.group(1)} in {p}")
                return spec
            s2 = tuple_re.sub(t, s)
            s2 = call_re.sub(lambda m: M[m.group(1)][1], s2)
            if s2 != s: open(p, "w").write(s2); changed.append(p)
print("\n".join(changed))
