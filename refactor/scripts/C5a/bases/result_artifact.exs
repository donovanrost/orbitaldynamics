# Real result artifacts: maps carrying a trajectory list, an execution report and payload metrics.
Orbital.Artifact.Spec.Equivalence.find_artifacts("study_results", fn
  %{"trajectories" => _, "execution_report" => _, "payload_metrics" => _} -> true
  _other -> false
end)
