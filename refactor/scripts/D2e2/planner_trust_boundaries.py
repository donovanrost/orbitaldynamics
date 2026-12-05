import re,pathlib
d=pathlib.Path("packages/orbital_dynamics/lib/orbital_dynamics/campaign_planner")
TB="OrbitalDynamics.CampaignEvidence.Feedback.TrustBoundaries"
def addalias(s):
    if "Feedback.TrustBoundaries" in s.split("defmodule",1)[1].split("\n  def",1)[0] and "alias OrbitalDynamics.CampaignEvidence.Feedback.TrustBoundaries" in s: return s
    m=re.search(r"\n  @moduledoc[^\n]*\n",s)
    return s[:m.end()]+"\n  alias "+TB+"\n"+s[m.end():]
for f in d.glob("*.ex"):
    s=f.read_text(); o=s
    s=re.sub(r"OperationalFeedbackSourceMetadata\.feedback_event_trust_boundary\(\s*trust_boundary,\s*field,\s*key,\s*\[\]\s*\)","TrustBoundaries.event_boundary(trust_boundary, field, key)",s)
    s=s.replace("OperationalFeedbackSourceMetadata.trust_boundary_context/1","TrustBoundaries.provenance_context/1")
    s=s.replace("OperationalFeedbackSourceMetadata.trust_boundary_summary/1","TrustBoundaries.source_summary/1")
    s=s.replace("OperationalFeedbackSourceMetadata.inferred_feedback_trust_boundaries/1","TrustBoundaries.inferred_boundaries/1")
    s=s.replace("OperationalFeedbackSourceMetadata.merge_feedback_trust_boundary_maps/1","TrustBoundaries.merge_maps/1")
    s=s.replace("OperationalFeedbackSourceMetadata.put_feedback_trust_boundary/4","TrustBoundaries.put_boundary/4")
    s=s.replace("RealizedFeedbackTrustBoundaries.provenance_boundaries/1","TrustBoundaries.provenance_boundaries/1")
    s=s.replace("RealizedFeedbackTrustBoundaries.activity_boundaries","TrustBoundaries.activity_boundaries")
    s=s.replace("RealizedFeedbackTrustBoundaries.put_timeline_boundary","TrustBoundaries.put_timeline_boundary")
    s=s.replace("RealizedFeedbackTrustBoundaries.put_boundary(boundaries, field, key, trust_boundaries, [])","TrustBoundaries.put_boundary(boundaries, field, key, trust_boundaries)")
    if s!=o and f.name!="realized_feedback_trust_boundaries.ex": s=addalias(s)
    if s!=o: f.write_text(s)
