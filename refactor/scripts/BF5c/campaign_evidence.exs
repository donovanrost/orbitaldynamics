# BF5c (BUG-G2-1): break the six namespace cycles of orbital_campaign_evidence.
# 1. The helpers `families/*` share move from `candidate_refresh` into the lowest namespace `Common`;
#    the dispatching side of `candidate_refresh` (source report summary, feedback source readers)
#    and the readiness source reports move beside the families that they call.
# 2..6. Small single-file cycles are merged into one directory namespace each.
ce = "Orbital.CampaignEvidence"

[
  # Common helpers (no dependency on families).
  {"#{ce}.CandidateRefresh.ValueEncoding", "#{ce}.Common.TokenEncoding"},
  {"#{ce}.CandidateRefresh.OperationalFeedback", "#{ce}.Common.OperationalFeedback"},
  {"#{ce}.CandidateRefresh.ResultArtifactTrustBoundary", "#{ce}.Common.ResultArtifactTrustBoundary"},
  {"#{ce}.CandidateRefresh.SourceObjectives", "#{ce}.Common.SourceObjectives"},
  {"#{ce}.CandidateRefresh.SourceReportSummary.Common", "#{ce}.Common.SourceReport"},
  {"#{ce}.CandidateRefresh.SourceReportSummary.Counts", "#{ce}.Common.SourceReport.Counts"},
  {"#{ce}.CandidateRefresh.StationAvailability", "#{ce}.Common.StationAvailability"},
  {"#{ce}.CandidateRefresh.StationCapacity", "#{ce}.Common.StationCapacity"},
  # The feedback source readers stay in candidate_refresh; they call the families.
  {"#{ce}.CandidateRefresh.OperationalFeedback.Assembly", "#{ce}.CandidateRefresh.FeedbackSources.Assembly"},
  {"#{ce}.CandidateRefresh.OperationalFeedback.Input", "#{ce}.CandidateRefresh.FeedbackSources.Input"},
  {"#{ce}.CandidateRefresh.OperationalFeedback.Provenance", "#{ce}.CandidateRefresh.FeedbackSources.Provenance"},
  {"#{ce}.CandidateRefresh.OperationalFeedback.RealizedActivitySourceRows", "#{ce}.CandidateRefresh.FeedbackSources.RealizedActivitySourceRows"},
  {"#{ce}.CandidateRefresh.OperationalFeedback.ResourceReportSources", "#{ce}.CandidateRefresh.FeedbackSources.ResourceReportSources"},
  {"#{ce}.CandidateRefresh.OperationalFeedback.ResultArtifactSources", "#{ce}.CandidateRefresh.FeedbackSources.ResultArtifactSources"},
  {"#{ce}.CandidateRefresh.OperationalFeedback.SourceDetails", "#{ce}.CandidateRefresh.FeedbackSources.SourceDetails"},
  {"#{ce}.CandidateRefresh.OperationalFeedback.SourceReports", "#{ce}.CandidateRefresh.FeedbackSources.SourceReports"},
  {"#{ce}.CandidateRefresh.OperationalFeedback.TimelineReportSources", "#{ce}.CandidateRefresh.FeedbackSources.TimelineReportSources"},
  # Dispatch side moves next to the families it dispatches to.
  {"#{ce}.CandidateRefresh.SourceReportSummary", "#{ce}.Families.SourceReportSummary"},
  {"#{ce}.OperationalReadinessSourceReports", "#{ce}.Families.OperationalReadiness.SourceReports"},
  {"#{ce}.SourceEntries", "#{ce}.Families.SourceEntries"},
  # Single-file cycles.
  {"#{ce}.BranchEventApplication", "#{ce}.DegradedSpacecraftBranches.EventApplication"},
  {"#{ce}.BranchOperationalFeedback", "#{ce}.DegradedSpacecraftBranches.OperationalFeedback"},
  {"#{ce}.DerivedDegradedSpacecraftBranches", "#{ce}.DegradedSpacecraftBranches.Derived"},
  {"#{ce}.ContactIntentPressureBranches", "#{ce}.ContactIntentRows.PressureBranches"},
  {"#{ce}.ContactIntentReviewRows", "#{ce}.ContactIntentRows.ReviewRows"},
  {"#{ce}.ReviewRowSources", "#{ce}.ContactIntentRows.ReviewRowSources"},
  {"#{ce}.ObjectivePressureContexts", "#{ce}.ObjectivePressure.Contexts"},
  {"#{ce}.ScoreTermIdentifiers", "#{ce}.ObjectivePressure.ScoreTermIdentifiers"},
  {"#{ce}.TimelineDiffContactFeedbackEvents", "#{ce}.TimelineDiffContact.FeedbackEvents"},
  {"#{ce}.TimelineDiffLinkQuality", "#{ce}.TimelineDiffContact.LinkQuality"},
  {"#{ce}.TimelineDiffObservationEvents", "#{ce}.TimelineDiffObservation.Events"},
  {"#{ce}.TimelineDiffObservationFeedbackEvents", "#{ce}.TimelineDiffObservation.FeedbackEvents"},
  {"#{ce}.TimelineDiffObservationFields", "#{ce}.TimelineDiffObservation.Fields"},
  {"#{ce}.TimelineDiffObservationIdentity", "#{ce}.TimelineDiffObservation.Identity"}
]
