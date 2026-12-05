"""D2d: point the callers of StrategyPressureRisk and the *_replay_risk modules at the registries."""
import re
B = "packages/orbital_dynamics/"
RK = "OrbitalDynamics.CampaignEvidence.Families.RiskKinds"

p = B + "lib/orbital_dynamics/campaign_planner/strategic_score_terms.ex"
s = open(p).read()
s = re.sub(r"StrategyPressureRisk\.(\w+?)_pressure_risk_count\(risk_indicators\)", r"RiskKinds.count(:\1, risk_indicators)", s)
s = s.replace("    StrategyPressureRisk\n", "")
s = re.sub(r"(  alias OrbitalDynamics\.CampaignPlanner\.\{\n)", r"  alias " + RK + "\n\n\\1", s, count=1) if "alias " + RK not in s else s
open(p, "w").write(s)

p = B + "lib/orbital_dynamics/campaign_planner/branch_comparison_context/risk_fields.ex"
s = open(p).read()
s = s.replace("alias OrbitalDynamics.CampaignPlanner.StrategyPressureRisk", "alias " + RK)
s = s.replace("&StrategyPressureRisk.station_reservation_expiration_pressure_risk?/1", "&RiskKinds.match?(:station_reservation_expiration, &1)")
open(p, "w").write(s)

p = B + "test/orbital_dynamics/campaign_planner/strategy_station_reservation_allocation_challenge_test.exs"
s = open(p).read()
s = s.replace("StrategyPressureRisk.station_reservation_expiration_pressure_risk_count(risks)", "RiskKinds.count(:station_reservation_expiration, risks)")
open(p, "w").write(s)

p = B + "lib/orbital_dynamics/campaign_planner/strategy_risk_indicators.ex"
s = open(p).read()
s = s.replace("  alias OrbitalDynamics.CandidateRefresh.AcceptedStateEvidenceAuthority\n", "  alias OrbitalDynamics.CampaignEvidence.Families.Risk\n  alias OrbitalDynamics.CandidateRefresh.AcceptedStateEvidenceAuthority\n")
s = s.replace("    CandidateSourceReplayRisk,\n", "")
s = s.replace("CandidateSourceReplayRisk.indicators(candidate_source, event_risks)", "Risk.indicators(candidate_source, event_risks)")
open(p, "w").write(s)
