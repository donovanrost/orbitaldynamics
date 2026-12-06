# BF5b: the review row families and the operator-review / handoff-manifest modules called each other
# in a cycle. Shared row helpers move into `Orbital.Review.Families.Support`; the six family-specific
# operator-review packagers move beside their family rows.
[
  {"Orbital.Review.OperatorReview.RowSupport", "Orbital.Review.Families.Support.RowSupport"},
  {"Orbital.Review.OperatorReview.CandidateRefreshWalk", "Orbital.Review.Families.Support.CandidateRefreshWalk"},
  {"Orbital.Review.OperatorReview.Capabilities", "Orbital.Review.Families.Support.Capabilities"},
  {"Orbital.Review.OperatorReview.PackageBuilder", "Orbital.Review.Families.Support.PackageBuilder"},
  {"Orbital.Review.HandoffManifest.ApprovalContextPolicy", "Orbital.Review.Families.Support.ApprovalContextPolicy"},
  {"Orbital.Review.HandoffManifest.CandidateDiffFields", "Orbital.Review.Families.Support.CandidateDiffFields"},
  {"Orbital.Review.HandoffManifest.JsonNormalization", "Orbital.Review.Families.Support.JsonNormalization"},
  {"Orbital.Review.HandoffManifest.StationCalendarContextFields", "Orbital.Review.Families.Support.StationCalendarContextFields"},
  {"Orbital.Review.HandoffManifest.GenericReviewPassthroughFields", "Orbital.Review.Families.Support.GenericReviewPassthroughFields"},
  {"Orbital.Review.HandoffManifest.GenericReviewActionPolicy", "Orbital.Review.Families.Support.GenericReviewActionPolicy"},
  {"Orbital.Review.HandoffManifest.ImportReadinessPolicy", "Orbital.Review.Families.Support.ImportReadinessPolicy"},
  {"Orbital.Review.HandoffManifest.ManifestMapNormalization", "Orbital.Review.Families.Support.ManifestMapNormalization"},
  {"Orbital.Review.HandoffManifest.OperationalReadinessContext", "Orbital.Review.Families.Support.OperationalReadinessContext"},
  {"Orbital.Review.HandoffManifest.ReviewRowMetadata", "Orbital.Review.Families.Support.ReviewRowMetadata"},
  {"Orbital.Review.HandoffManifest.BranchEvidenceFields", "Orbital.Review.Families.Support.BranchEvidenceFields"},
  {"Orbital.Review.HandoffManifest.StrategyRecommendationContext", "Orbital.Review.Families.Support.StrategyRecommendationContext"},
  {"Orbital.Review.OperatorReview.CommandWindow", "Orbital.Review.Families.CommandWindow.OperatorPackage"},
  {"Orbital.Review.OperatorReview.StationCalendar", "Orbital.Review.Families.StationCalendar.OperatorPackage"},
  {"Orbital.Review.OperatorReview.ContactIntent", "Orbital.Review.Families.ContactIntent.OperatorPackage"},
  {"Orbital.Review.OperatorReview.OperationalTimeline", "Orbital.Review.Families.OperationalTimeline.OperatorPackage"},
  {"Orbital.Review.OperatorReview.ResourceProjection", "Orbital.Review.Families.ResourceProjection.OperatorPackage"},
  {"Orbital.Review.OperatorReview.Suppression", "Orbital.Review.Families.Suppression.OperatorPackage"}
]
