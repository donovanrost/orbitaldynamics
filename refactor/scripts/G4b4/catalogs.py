"""G4b4: register moved aggregator specs in package catalogs, fold CentralCatalog's infer into SpecCatalog."""
import re, pathlib
def add(path, mods):
    p = pathlib.Path(path); s = p.read_text()
    m = re.search(r"(def contract_modules do\s*\[\n)(.*?)(\n    \])", s, re.S)
    items = [x.strip().rstrip(",") for x in m.group(2).split("\n") if x.strip()]
    items = sorted(set(items + mods))
    body = ",\n".join("      " + i for i in items)
    p.write_text(s[:m.start(2)] + body + s[m.end(2):])
add("packages/orbital_campaign/lib/orbital_dynamics/campaign/artifact_catalog.ex",
    ["OrbitalDynamics.Contracts.CampaignPlanSpec"])
add("packages/orbital_replanning/lib/orbital_dynamics/replanning/artifact_catalog.ex",
    ["OrbitalDynamics.CampaignPlanner.CampaignRepairSpec", "OrbitalDynamics.CampaignPlanner.CampaignStrategySpec",
     "OrbitalDynamics.CampaignPlanner.StrategyRecommendationSpec"])

def ren(path, entries):
    p = pathlib.Path(path); lines = p.read_text().split("\n")
    key = lambda l: re.match(r'  \{"([^"]*)"', l).group(1)
    for e in entries:
        e = "  " + e
        idx = [n for n, l in enumerate(lines) if l.startswith("  {")]
        pos = next((n for n in idx if key(lines[n]) > key(e)), None)
        if pos is None:
            last = idx[-1]; lines[last] += ","; lines.insert(last + 1, e)
        else:
            lines.insert(pos, e + ",")
    p.write_text("\n".join(lines))
ren("refactor/renames/orbital_campaign.exs", [
 '{"OrbitalDynamics.Contracts.CampaignPlanSpec", "Orbital.Campaign.Contracts.CampaignPlanSpec"}',
 '{"OrbitalDynamics.Contracts.CampaignPlanSpec.Checks", "Orbital.Campaign.Contracts.CampaignPlanSpec.Checks"}'])
ren("refactor/renames/orbital_replanning.exs", [
 '{"OrbitalDynamics.CampaignPlanner.CampaignRepairSpec", "Orbital.Replanning.CampaignRepairSpec"}',
 '{"OrbitalDynamics.CampaignPlanner.CampaignStrategySpec", "Orbital.Replanning.CampaignStrategySpec"}',
 '{"OrbitalDynamics.CampaignPlanner.StrategyRecommendationSpec", "Orbital.Replanning.StrategyRecommendationSpec"}',
 '{"OrbitalDynamics.CampaignPlanner.StrategyRecommendationSpec.Checks", "Orbital.Replanning.StrategyRecommendationSpec.Checks"}',
 '{"OrbitalDynamics.Contracts.CampaignRepairSpec.Checks", "Orbital.Replanning.Contracts.CampaignRepairSpec.Checks"}',
 '{"OrbitalDynamics.Contracts.CampaignStrategySpec.Checks", "Orbital.Replanning.Contracts.CampaignStrategySpec.Checks"}'])
