"""D2d: point strategy_handoff_contracts at the RiskContext registry (no other change)."""
import re
p = "packages/orbital_dynamics/lib/orbital_dynamics/contracts/strategy_handoff_contracts.ex"
s = open(p).read()
RC = "OrbitalDynamics.CampaignEvidence.Families.RiskContext"
for mod, fam in [("OperationalFeedback", "operational_feedback"), ("TimelineActivityLifecycleState", "timeline_activity_lifecycle_state"),
                 ("TimelinePreservation", "timeline_preservation"), ("TimelineActivityPrecondition", "timeline_activity_precondition"),
                 ("TimelineIntegrity", "timeline_integrity"), ("ValidationRefresh", "validation_refresh")]:
    s = s.replace(f"OrbitalDynamics.RecommendationRiskContext.{mod}.field_pairs()", f"{RC}.field_pairs(:{fam})")
a = s.index("  @strategy_recommendation_risk_context_specs [")
b = s.index("  ]\n", a)
block = re.sub(r":([a-z_]+)_context\b", r":\1", s[a:b])
s = s[:a] + block + s[b:]
s = re.sub(r"@strategy_recommendation_context_key_functions OrbitalDynamics\.RecommendationRiskContext\.__info__\(.*?\|> Enum\.sort\(\)\n",
           "@strategy_recommendation_context_key_functions " + RC + ".contexts()\n", s, flags=re.S)
s = s.replace("&apply(OrbitalDynamics.RecommendationRiskContext, &1, [])", RC + ".context_keys(&1)")
s = s.replace("apply(OrbitalDynamics.RecommendationRiskContext, context_function, [risks])", RC + ".context(context_function, risks)")
open(p, "w").write(s)
