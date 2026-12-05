import re,pathlib
root=pathlib.Path("packages/orbital_dynamics/lib/orbital_dynamics/candidate_refresh")
TB="OrbitalDynamics.CampaignEvidence.Feedback.TrustBoundaries"
kinds=["timeline_feedback","operational_timeline","timeline_diff","command_window","maneuver_review"]
# facade
p=root/"operational_feedback.ex"; s=p.read_text()
s=s.replace("  alias OrbitalDynamics.CampaignEvidence.Feedback.{Normalization, Validation}","  alias OrbitalDynamics.CampaignEvidence.Feedback.{Normalization, TrustBoundaries, Validation}")
s=s.replace("  alias __MODULE__.SourceTrustBoundaries\n","")
s=re.sub(r"  def source_result_artifact_trust_boundaries\(sources\),\n    do: SourceTrustBoundaries.*?\n","  def source_result_artifact_trust_boundaries(sources), do: TrustBoundaries.source_boundaries(sources)\n",s)
for k in kinds:
    s=re.sub(r"  def source_%s_trust_boundaries\(reports\),\n    do: SourceTrustBoundaries.*?\n"%k,"  def source_%s_trust_boundaries(reports),\n    do: TrustBoundaries.report_boundaries(reports, :%s)\n"%(k,k),s)
    s=re.sub(r"  def put_source_%s_trust_boundary\(feedback, reports\),\n    do: SourceTrustBoundaries.*?\n\n"%k,"",s)
p.write_text(s)
# timeline_report_sources
p=root/"operational_feedback/timeline_report_sources.ex"; s=p.read_text()
s=s.replace("  alias OrbitalDynamics.CandidateRefresh.OperationalFeedback\n","  alias OrbitalDynamics.CampaignEvidence.Feedback.TrustBoundaries\n  alias OrbitalDynamics.CandidateRefresh.OperationalFeedback\n")
for k in kinds:
    s=s.replace("OperationalFeedback.put_source_%s_trust_boundary(reports)"%k,"TrustBoundaries.put_single(reports, :%s)"%k)
p.write_text(s)
p=root/"operational_feedback/aggregation.ex"; s=p.read_text()
s=s.replace("  alias OrbitalDynamics.CandidateRefresh.OperationalFeedback.SourceTrustBoundaries\n","")
s=s.replace("alias OrbitalDynamics.CampaignEvidence.Feedback.Normalization","alias OrbitalDynamics.CampaignEvidence.Feedback.{Normalization, TrustBoundaries}")
s=s.replace("    |> put_source_result_artifact_trust_boundary(sources)","    |> TrustBoundaries.put_source_boundary(sources)")
s=re.sub(r"\n  defp put_source_result_artifact_trust_boundary.*?\n  end\n","",s,flags=re.S)
p.write_text(s)
p=root/"operational_feedback/source_provenance.ex"; s=p.read_text()
s=s.replace("  alias OrbitalDynamics.CandidateRefresh.OperationalFeedback.SourceTrustBoundaries\n","  alias OrbitalDynamics.CampaignEvidence.Feedback.TrustBoundaries\n")
s=s.replace("SourceTrustBoundaries.source_result_artifact_trust_boundaries(sources)","TrustBoundaries.source_boundaries(sources)")
p.write_text(s)
(root/"operational_feedback/source_trust_boundaries.ex").unlink()
