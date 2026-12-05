"""D2d: point the strategy recommendation tests at Families.RiskContext."""
import re
p = "packages/orbital_dynamics/test/orbital_dynamics/campaign_planner/strategy_recommendation_pressure_handoff_test.exs"
s = open(p).read()
RC = "OrbitalDynamics.CampaignEvidence.Families.RiskContext"
snake = lambda m: re.sub(r"(?<!^)(?=[A-Z])", "_", m).lower()
s = s.replace("OrbitalDynamics.RecommendationRiskContext.ValidationRefresh.field_specs()",
              "for({family, scope} <- [model_acceptance: \"model_acceptance\", schema_validation: \"schema_validation\", validation_safety_case: \"validation_safety_case\", refresh_budget: \"refresh_budget\", freshness: \"refresh_freshness\"], {field, keys} <- " + RC + ".field_pairs(family), do: {field, keys, scope})")
s = re.sub(r"OrbitalDynamics\.RecommendationRiskContext\.([A-Z][A-Za-z]+)\.field_pairs\(\)", lambda m: f"{RC}.field_pairs(:{snake(m.group(1))})", s)
s = re.sub(r"OrbitalDynamics\.RecommendationRiskContext\.([A-Z][A-Za-z]+)\.context_keys\(\)", lambda m: f"{RC}.context_keys(:{snake(m.group(1))})", s)
s = re.sub(r"OrbitalDynamics\.RecommendationRiskContext\.([A-Z][A-Za-z]+)\.context\(risks\)", lambda m: f"{RC}.context(:{snake(m.group(1))}, risks)", s)
open(p, "w").write(s)
