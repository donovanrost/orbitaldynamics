defmodule Orbital.Resources.ResourceStateTrace.TraceSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "resource_state_trace.v1",
    family: "resource_state_trace",
    version: 1,
    nested_contracts: []

  field(:schema_contract, :string, required: true, const: "resource_state_trace.v1")
  field(:id, :stable_id, required: true)
  field(:model, :string, required: true, const: "tier_1_declared_activity_resource_state_trace")
  field(:spacecraft_id, :stable_id, required: true)
  field(:status, enum(["clear", "limit_exceeded", "review_required"]), required: true)

  field(:initial_state, nested(Orbital.Resources.ResourceStateTrace.TraceSpec.InitialState),
    required: true
  )

  field(:final_state, nested(Orbital.Resources.ResourceStateTrace.TraceSpec.InitialState),
    required: true
  )

  field(:input_activity_count, :integer, required: true, min: 0)
  field(:applied_activity_count, :integer, required: true, min: 0)
  field(:ignored_activity_count, :integer, required: true, min: 0)
  field(:invalid_activity_count, :integer, required: true, min: 0)

  field(:invalid_activity_ids, list_of(:stable_id),
    required: true,
    schema: %{"uniqueItems" => true}
  )

  field(:trace_rows, list_of(nested(Orbital.Resources.ResourceStateTrace.TraceSpec.TraceRows)),
    required: true
  )

  field :invalid_activities, list_of(:object), required: true do
    field(:id, :stable_id, required: true)
    field(:activity_id, :stable_id, required: true)
    field(:reason_codes, list_of(:string), required: true, schema: %{"uniqueItems" => true})
    field(:review_status, :string, required: true, const: "operator_review_required")
    field(:source_activity, :map, required: true, schema: %{"additionalProperties" => true})
  end

  field(:violation_count, :integer, required: true, min: 0)

  field(
    :violation_types,
    list_of(
      enum([
        "battery_depletion",
        "battery_overflow",
        "recorder_depletion",
        "recorder_overflow"
      ])
    ),
    required: true,
    schema: %{"uniqueItems" => true}
  )

  field(:activity_ids_by_violation_type, map_of(list_of(:stable_id)),
    required: true,
    schema: %{
      "additionalProperties" => %{
        "items" => %{
          "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
          "type" => "string"
        },
        "type" => "array",
        "uniqueItems" => true
      },
      "type" => "object"
    }
  )

  field(:assumptions, :map, required: true, schema: %{"additionalProperties" => true})
  field(:provenance, :map, required: true, schema: %{"additionalProperties" => true})

  field(:model_limits, :list,
    required: true,
    const: {:source, {Orbital.Resources.ResourceStateTrace, :model_limits, []}}
  )

  # Bridge: the cross-field checks still live in the hand-written
  # validator. Primitive field checks are derived above and run first, so this only runs on
  # artifacts that pass them.
  def semantic_checks(artifact, path),
    do: Orbital.Resources.ResourceStateTrace.ContractChecks.validate([], path, artifact)
end
