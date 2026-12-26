defmodule Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.AuthorityContextEvaluation do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :mode, enum(["explicit", "missing", "invalid"]), required: true
  field :eligibility_status, enum(["eligible", "non_eligible"]), required: true
  field :outcome, enum(["policy_evaluation_allowed", "blocked_by_policy"]), required: true

  field :reason_code,
        enum([
          "authority_context_valid",
          "ambiguous_authority_context_options",
          "invalid_authority_context_options",
          "missing_authority_context_mode",
          "invalid_authority_context_mode",
          "missing_authority_context",
          "malformed_authority_context",
          "authority_context_not_yet_effective",
          "stale_authority_context"
        ]),
        required: true

  field :reason, :string, required: true, min: 1

  field :provenance, nested(Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.Provenance),
    required: true

  field :authority_context_id, :string,
    pattern: Orbital.Artifact.Patterns.sha256("authority_context:")

  field :authority_source, :string, min: 1

  field :evaluation_time, :string,
    pattern: Orbital.Artifact.Patterns.utc_suffix(),
    schema: %{"format" => "date-time"}

  field :source_revision, :string, min: 1
  field :validation_errors, list_of(:map)
end
