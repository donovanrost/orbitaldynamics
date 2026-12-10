defmodule Orbital.Resources.ResourceStateTrace.TraceSpec.TraceRows do
  @moduledoc false

  use Orbital.Artifact.Spec,
    fragment: true,
    schema_keywords: [
      {"allOf",
       [
         %{
           "if" => %{"required" => ["downlink_link_budget"]},
           "then" => %{
             "properties" => %{
               "limit_evidence" => %{
                 "required" => [
                   "downlink_link_budget_id",
                   "requested_data_removed_mb",
                   "status_eligible_data_removed_mb",
                   "link_budget_supported_volume_mb",
                   "link_budget_applied_data_removed_mb",
                   "link_budget_limited_data_removed_mb",
                   "unused_link_budget_volume_mb"
                 ]
               },
               "provenance" => %{"required" => ["downlink_link_budget_id"]}
             }
           }
         }
       ]}
    ]

  field(:id, :stable_id, required: true)
  field(:activity_id, :stable_id, required: true)
  field(:activity_type, :string, required: true)
  field(:spacecraft_id, :stable_id, required: true)
  field(:starts_at_s, :number, required: true)
  field(:ends_at_s, :number, required: true)
  field(:effect_at_s, :number, required: true)
  field(:effect_status, enum(["applied", "ignored"]), required: true)
  field(:ignored_reason, :string, required: true, nullable: true)

  field(
    :state_status,
    enum(["nominal", "overflow", "depletion", "overflow_and_depletion", "ignored"]),
    required: true
  )

  field(:declared_effects, nested(Orbital.Resources.ResourceStateTrace.TraceSpec.DeclaredEffects),
    required: true
  )

  field(:applied_effects, nested(Orbital.Resources.ResourceStateTrace.TraceSpec.DeclaredEffects),
    required: true
  )

  field(:state_before, nested(Orbital.Resources.ResourceStateTrace.TraceSpec.StateBefore),
    required: true
  )

  field(:state_after, nested(Orbital.Resources.ResourceStateTrace.TraceSpec.StateBefore),
    required: true
  )

  field :limit_evidence, :object, required: true do
    field(:unconstrained_battery_energy_remaining_wh, :number, required: true)
    field(:unconstrained_recorder_used_mb, :number, required: true)
    field(:battery_depletion_wh, :number, required: true, min: 0.0)
    field(:battery_overflow_wh, :number, required: true, min: 0.0)
    field(:recorder_depletion_mb, :number, required: true, min: 0.0)
    field(:recorder_overflow_mb, :number, required: true, min: 0.0)
    field(:downlink_link_budget_id, :string)
    field(:link_budget_applied_data_removed_mb, :number, min: 0.0)
    field(:link_budget_limited_data_removed_mb, :number, min: 0.0)
    field(:link_budget_supported_volume_mb, :number, min: 0.0)
    field(:requested_data_removed_mb, :number, min: 0.0)
    field(:status_eligible_data_removed_mb, :number, min: 0.0)
    field(:unused_link_budget_volume_mb, :number, min: 0.0)
  end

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

  field(:assumptions, :map, required: true, schema: %{"additionalProperties" => true})
  field(:provenance, :map, required: true, schema: %{"additionalProperties" => true})

  field(:downlink_pass_capacity, :object)
  field(:downlink_link_budget, nested(Orbital.Link.DownlinkLinkBudget.Spec))
end
