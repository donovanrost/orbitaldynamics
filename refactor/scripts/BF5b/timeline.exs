# BF5b: the diff / transition / replay modules call each other in a cycle; they are one
# namespace (`Orbital.Timeline.Transitions`).
[
  {"Orbital.Timeline.Diff", "Orbital.Timeline.Transitions.Diff"},
  {"Orbital.Timeline.DiffRow", "Orbital.Timeline.Transitions.DiffRow"},
  {"Orbital.Timeline.RevisionReplay", "Orbital.Timeline.Transitions.RevisionReplay"},
  {"Orbital.Timeline.Transition", "Orbital.Timeline.Transitions.Transition"},
  {"Orbital.Timeline.TransitionApplication", "Orbital.Timeline.Transitions.TransitionApplication"},
  {"Orbital.Timeline.TransitionIntegrity", "Orbital.Timeline.Transitions.TransitionIntegrity"}
]
