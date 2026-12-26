defmodule Orbital.Governance.Policy.PolicyDecisionSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "policy_decision.v2",
    revision: 2,
    family: "policy_decision",
    version: 2,
    nested_contracts: ["approval_requirement.v2", "authority_context.v2"]

  schema_contract_field()

  field(:classification, enum({Orbital.Governance.Policy, :capabilities, [], :classifications}),
    required: true
  )

  field(:policy_bundle_id, :stable_id)
  field(:rule_matches, list_of(nested(Orbital.Governance.ArtifactFragments.RuleMatches)))

  field :escalations, list_of(:object) do
    field(:classification, enum({Orbital.Governance.Policy, :capabilities, [], :classifications}))
    field(:escalation_level, :string)
    field(:escalation_queue, :string)
    field(:escalation_role, :string)
    field(:required_authority, :string)
    field(:rule_id, :stable_id)
    field(:sla_s, :number)
  end

  field(:approval_requirement_count, :integer, min: 0)
  field(:risk_count, :integer, min: 0)
  field(:fallback_policy, :map)
  field(:eligibility_status, :string)

  field :authority_context, :object, closed: true do
    field(:schema_contract, :string, required: true, const: "authority_context.v2")

    field(:authority_context_id, :string,
      required: true,
      pattern: Orbital.Artifact.Patterns.sha256("authority_context:")
    )

    field(:authority_source, :string, required: true, min: 1)
    field(:source_revision, :string, required: true, min: 1)

    field(:effective_from, :string,
      required: true,
      pattern: Orbital.Artifact.Patterns.utc_suffix(),
      schema: %{"format" => "date-time"}
    )

    field(:valid_until, :string,
      required: true,
      pattern: Orbital.Artifact.Patterns.utc_suffix(),
      schema: %{"format" => "date-time"}
    )

    field(:evaluation_time, :string,
      required: true,
      pattern: Orbital.Artifact.Patterns.utc_suffix(),
      schema: %{"format" => "date-time"}
    )
  end

  field :authority_context_evaluation, :object do
    field(:mode, enum(["explicit", "missing", "invalid"]), required: true)
    field(:eligibility_status, enum(["eligible", "non_eligible"]), required: true)
    field(:outcome, enum(["policy_evaluation_allowed", "blocked_by_policy"]), required: true)

    field(
      :reason_code,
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
    )

    field(:reason, :string, required: true, min: 1)

    field :provenance, :object, required: true do
      field(:input_source, :string, required: true, const: "caller_supplied")
      field(:validation, :string, required: true, const: "deterministic_no_wall_clock")
      field(:operation, enum(["constructor", "policy_boundary"]), required: true)
      field(:authority_context_mode_supplied, :boolean, required: true)
      field(:authority_context_supplied, :boolean, required: true)
      field(:provided_authority_context, :map)
      field(:provided_authority_context_mode, :map)
      field(:provided_options, :map)
    end

    field(:authority_context_id, :string,
      pattern: Orbital.Artifact.Patterns.sha256("authority_context:")
    )

    field(:authority_source, :string, min: 1)

    field(:evaluation_time, :string,
      pattern: Orbital.Artifact.Patterns.utc_suffix(),
      schema: %{"format" => "date-time"}
    )

    field(:source_revision, :string, min: 1)
    field(:validation_errors, list_of(:map))
  end

  field(:assumptions, :map, schema: %{"additionalProperties" => true})

  field(
    :model_limits,
    list_of(enum({Orbital.Governance.Policy, :capabilities, [], :known_limits}))
  )

  # Cross-field checks live in `Checks`; the primitive field checks derived above run first.
  def semantic_checks(artifact, path),
    do:
      Orbital.Governance.Policy.PolicyDecisionSpec.Checks.validate(
        [],
        path,
        artifact,
        Orbital.Governance.Policy.model_limits(),
        Orbital.Governance.Contracts.PolicyFieldGroups.rule_match()
      )
end
