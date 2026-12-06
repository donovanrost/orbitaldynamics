defmodule OrbitalDynamics.CandidateRefresh.CandidateRefreshSpec.PolicyDecision do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :classification,
        enum(["auto_approvable", "operator_review_required", "blocked_by_policy"])

  field :escalations,
        list_of(nested(OrbitalDynamics.CandidateRefresh.CandidateRefreshSpec.Escalations))

  field :policy_bundle_id, :stable_id
end
