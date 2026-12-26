defmodule Orbital.Resources.ResourceFilter.ReportSpec.PolicyDecision do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field(:schema_contract, :string,
    required: true,
    description: "Stable executable contract identifier",
    const: "policy_decision.v2"
  )

  field(
    :classification,
    enum(["auto_approvable", "operator_review_required", "blocked_by_policy"]),
    required: true
  )

  field(:approval_requirement_count, :integer, min: 0)
  field(:assumptions, :map, schema: %{"additionalProperties" => true})

  field :authority_context, :object, closed: true do
    field(:schema_contract, :string, required: true, const: "authority_context.v1")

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

  field(:eligibility_status, :string)

  field :escalations, list_of(:object) do
    field(
      :classification,
      enum(["auto_approvable", "operator_review_required", "blocked_by_policy"])
    )

    field(:escalation_level, :string)
    field(:escalation_queue, :string)
    field(:escalation_role, :string)
    field(:required_authority, :string)
    field(:rule_id, :stable_id)
    field(:sla_s, :number)
  end

  field(:fallback_policy, :map)

  field(
    :model_limits,
    list_of(
      enum([
        "artifact_classification_only",
        "no_command_execution",
        "no_schedule_mutation",
        "no_external_authority_lookup",
        "no_multi_step_workflow_execution"
      ])
    )
  )

  field(:policy_bundle_id, :stable_id)
  field(:risk_count, :integer, min: 0)
  field(:rule_matches, list_of(nested(Orbital.Resources.ResourceFilter.ReportSpec.RuleMatches)))
end
