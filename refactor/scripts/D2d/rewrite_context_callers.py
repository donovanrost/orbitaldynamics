"""D2d: replace the RecommendationRiskContext merge chains with Families.RiskContext.all/2."""
import re
for p in ["packages/orbital_dynamics/lib/orbital_dynamics/cadence_import/strategy_recommendation_context.ex",
          "packages/orbital_dynamics/lib/orbital_dynamics/operator_review/strategy_recommendation.ex"]:
    s = open(p).read()
    a = s.index("    |> Map.merge(OrbitalDynamics.RecommendationRiskContext.validation_refresh_context(risks))")
    end_marker = "timeline_preservation_context(risks))\n"
    b = s.index(end_marker, a) + len(end_marker)
    s = s[:a] + "    |> Map.merge(RiskContext.all(risks, %{resource_margin: resource_margin_context_rows}))\n" + s[b:]
    open(p, "w").write(s)

p = "packages/orbital_dynamics/lib/orbital_dynamics/cadence_import/strategy_recommendation_manifest_row.ex"
s = open(p).read()
a = s.index("    |> Map.merge(\n      Map.take(row, OrbitalDynamics.RecommendationRiskContext.validation_refresh_context_keys())")
end_marker = "timeline_preservation_context_keys()\n      )\n    )\n"
b = s.index(end_marker, a) + len(end_marker)
s = s[:a] + "    |> Map.merge(Map.take(row, RiskContext.all_context_keys()))\n" + s[b:]
open(p, "w").write(s)

for p in ["packages/orbital_dynamics/lib/orbital_dynamics/cadence_import/strategy_recommendation_context.ex",
          "packages/orbital_dynamics/lib/orbital_dynamics/operator_review/strategy_recommendation.ex",
          "packages/orbital_dynamics/lib/orbital_dynamics/cadence_import/strategy_recommendation_manifest_row.ex"]:
    s = open(p).read()
    if "alias OrbitalDynamics.CampaignEvidence.Families.RiskContext" not in s:
        s = s.replace("  @moduledoc false\n", "  @moduledoc false\n\n  alias OrbitalDynamics.CampaignEvidence.Families.RiskContext\n", 1)
    open(p, "w").write(s)
