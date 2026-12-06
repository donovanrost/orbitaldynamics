# BF5b: activity normalize / timeline / lifecycle-policy modules call each other in a cycle; they are one
# namespace (`Orbital.Activity.Timeline`). `Orbital.Activity.Lifecycle` itself (a leaf) stays.
[
  {"Orbital.Activity.Normalize", "Orbital.Activity.Timeline.Normalize"},
  {"Orbital.Activity.Lifecycle.EventPolicy", "Orbital.Activity.Timeline.Lifecycle.EventPolicy"},
  {"Orbital.Activity.Lifecycle.InvalidStateInputPolicy", "Orbital.Activity.Timeline.Lifecycle.InvalidStateInputPolicy"},
  {"Orbital.Activity.Lifecycle.StateInputPolicy", "Orbital.Activity.Timeline.Lifecycle.StateInputPolicy"},
  {"Orbital.Activity.Lifecycle.StatePolicy", "Orbital.Activity.Timeline.Lifecycle.StatePolicy"},
  {"Orbital.Activity.Lifecycle.StateSummaryMetricsPolicy", "Orbital.Activity.Timeline.Lifecycle.StateSummaryMetricsPolicy"},
  {"Orbital.Activity.Lifecycle.StateSummaryPolicy", "Orbital.Activity.Timeline.Lifecycle.StateSummaryPolicy"},
  {"Orbital.Activity.Lifecycle.StateSummaryRowPolicy", "Orbital.Activity.Timeline.Lifecycle.StateSummaryRowPolicy"},
  {"Orbital.Activity.Lifecycle.TransitionPolicy", "Orbital.Activity.Timeline.Lifecycle.TransitionPolicy"},
  {"Orbital.Activity.Lifecycle.TransitionReviewPolicy", "Orbital.Activity.Timeline.Lifecycle.TransitionReviewPolicy"}
]
