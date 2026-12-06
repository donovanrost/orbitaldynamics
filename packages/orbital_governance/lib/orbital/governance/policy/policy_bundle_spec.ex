defmodule Orbital.Governance.Policy.PolicyBundleSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "policy_bundle.v2",
    family: "policy_bundle",
    version: 2,
    nested_contracts: ["policy_decision.v2", "approval_requirement.v2"]

  schema_contract_field()
  field(:id, :stable_id, required: true)

  field :approval_policy, :object, required: true do
    field(:auto_approvable_approval_count_limit, :number)
    field(:auto_approvable_risk_limit, :number)
    field(:blocked_risk_types, list_of(:string))
    field(:operator_review_risk_limit, :number)

    field :action_rules, list_of(:object) do
      field(:action, :string)
      field(:actions, list_of(:string))
      field(:activity_type, :string)
      field(:activity_types, list_of(:string))
      field(:actual_completion_fraction, :number)
      field(:actual_completion_fraction_max, :number)
      field(:actual_completion_fraction_min, :number)
      field(:actual_downlink_completion_ratio, :number)
      field(:allocation_reason, :string)
      field(:allocation_reasons, list_of(:string))
      field(:allocation_status, :string)
      field(:allocation_statuses, list_of(:string))
      field(:antenna_available, :boolean)
      field(:application_status, :string)
      field(:application_statuses, list_of(:string))
      field(:approval_status, :string)
      field(:approval_statuses, list_of(:string))

      field(
        :scheduler_handoff_status,
        enum({Orbital.Governance.Policy, :capabilities, [], :scheduler_handoff_statuses})
      )

      field(
        :scheduler_handoff_statuses,
        list_of(enum({Orbital.Governance.Policy, :capabilities, [], :scheduler_handoff_statuses}))
      )

      field(:capacity_fraction, :number)
      field(:capacity_fraction_max, :number)
      field(:capacity_fraction_min, :number)

      field(
        :classification,
        enum({Orbital.Governance.Policy, :capabilities, [], :classifications})
      )

      field(:command_result, :string)
      field(:command_results, list_of(:string))
      field(:command_success, :boolean)
      field(:command_success_factor, :number)
      field(:command_success_factor_max, :number)
      field(:command_success_factor_min, :number)
      field(:command_success_factor_source, :string)
      field(:contact_result, :string)
      field(:contact_results, list_of(:string))
      field(:contact_success, :boolean)
      field(:contact_success_factor, :number)
      field(:contact_success_factor_max, :number)
      field(:contact_success_factor_min, :number)
      field(:contact_success_factor_source, :string)
      field(:contention_window_s, :number)
      field(:contention_window_s_min, :number, min: 0)
      field(:degraded, :boolean)
      field(:direction, :string)
      field(:directions, list_of(:string))
      field(:effective_allocation_status, :string)
      field(:effective_allocation_statuses, list_of(:string))
      field(:escalation_level, :string)
      field(:escalation_queue, :string)
      field(:escalation_role, :string)
      field(:event_type, :string)
      field(:event_types, list_of(:string))
      field(:feasibility_status, :string)
      field(:feedback_scope, :string)
      field(:feedback_scopes, list_of(:string))
      field(:feedback_source, :string)
      field(:feedback_sources, list_of(:string))
      field(:first_resource_pressure_kind, :string)
      field(:first_resource_pressure_kinds, list_of(:string))
      field(:ground_station_id, :string)
      field(:ground_station_ids, list_of(:string))
      field(:id, :stable_id)
      field(:locked, :boolean)
      field(:maneuver_result, :string)
      field(:maneuver_results, list_of(:string))
      field(:maneuver_success_factor, :number)
      field(:maneuver_success_factor_max, :number)
      field(:maneuver_success_factor_min, :number)
      field(:maneuver_success_factor_source, :string)
      field(:max_concurrent_contacts, :integer, min: 0)
      field(:max_concurrent_contacts_min, :integer, min: 0)
      field(:observation_result, :string)
      field(:observation_results, list_of(:string))
      field(:observation_success_factor, :number)
      field(:observation_success_factor_max, :number)
      field(:observation_success_factor_min, :number)
      field(:observation_success_factor_source, :string)
      field(:operator_action_reason, :string)
      field(:operator_action_reasons, list_of(:string))
      field(:overlap_contact_pair_count, :integer, min: 0)
      field(:overlap_contact_pair_count_min, :integer, min: 0)
      field(:overlap_duration_s, :number)
      field(:overlap_duration_s_min, :number, min: 0)
      field(:payload_available, :boolean)
      field(:planned_protection_categories, list_of(:string))
      field(:planned_protection_category, :string)
      field(:planned_protection_decision, :string)
      field(:planned_protection_decisions, list_of(:string))

      field(
        :policy_classification,
        enum({Orbital.Governance.Policy, :capabilities, [], :classifications})
      )

      field(
        :policy_classifications,
        list_of(enum({Orbital.Governance.Policy, :capabilities, [], :classifications}))
      )

      field(:priority_field_without_numeric_evidence, :string)
      field(:priority_fields_without_numeric_evidence, list_of(:string))
      field(:priority_fields_without_numeric_evidence_count, :integer, min: 0)
      field(:priority_fields_without_numeric_evidence_count_min, :integer, min: 0)
      field(:reason, :string)
      field(:replacement_protection_categories, list_of(:string))
      field(:replacement_protection_category, :string)
      field(:replacement_protection_decision, :string)
      field(:replacement_protection_decisions, list_of(:string))
      field(:replacement_timeline_integrity_issue_type, :string)
      field(:replacement_timeline_integrity_issue_types, list_of(:string))
      field(:replacement_timeline_integrity_status, :string)
      field(:replacement_timeline_integrity_statuses, list_of(:string))
      field(:required_authority, :string)
      field(:required_capacity_fraction, :number)
      field(:required_operator_action, :string)
      field(:required_operator_actions, list_of(:string))
      field(:requirement_type, :string)
      field(:requirement_types, list_of(:string))
      field(:resolution_issue, :string)
      field(:resolution_issues, list_of(:string))
      field(:resolution_status, :string)
      field(:resolution_statuses, list_of(:string))
      field(:resource_blocking_dimension, :string)
      field(:resource_blocking_dimensions, list_of(:string))
      field(:resource_pressure_status, :string)
      field(:resource_pressure_statuses, list_of(:string))
      field(:resource_pressure_type, :string)
      field(:resource_pressure_types, list_of(:string))
      field(:resource_scope, :string)
      field(:resource_scopes, list_of(:string))
      field(:resource_source_qualities, list_of(:string))
      field(:resource_source_quality, :string)
      field(:resource_trust_boundaries, list_of(:string))
      field(:resource_trust_boundary, :string)
      field(:resource_trust_boundary_status, :string)
      field(:resource_trust_boundary_statuses, list_of(:string))
      field(:review_queue, :string)
      field(:review_queue_key, :string)
      field(:review_queue_keys, list_of(:string))
      field(:review_queues, list_of(:string))
      field(:risk_reason, :string)
      field(:risk_type, :string)
      field(:risk_types, list_of(:string))
      field(:selected_priority_source, :string)
      field(:selected_priority_sources, list_of(:string))
      field(:selection_reason, :string)
      field(:selection_reasons, list_of(:string))
      field(:sla_s, :number)
      field(:source_event_type, :string)
      field(:source_event_types, list_of(:string))
      field(:source_protection_categories, list_of(:string))
      field(:source_protection_category, :string)
      field(:source_protection_decision, :string)
      field(:source_protection_decisions, list_of(:string))
      field(:source_timeline_integrity_issue_type, :string)
      field(:source_timeline_integrity_issue_types, list_of(:string))
      field(:source_timeline_integrity_status, :string)
      field(:source_timeline_integrity_statuses, list_of(:string))
      field(:spacecraft_id, :string)
      field(:spacecraft_ids, list_of(:string))
      field(:station_availabilities, list_of(:string))
      field(:station_availability, :string)
      field(:station_calendar_ambiguous_entry_count, :integer, min: 0)
      field(:station_calendar_ambiguous_entry_count_max, :integer, min: 0)
      field(:station_calendar_ambiguous_entry_count_min, :integer, min: 0)
      field(:station_calendar_ambiguous_entry_id, :string)
      field(:station_calendar_ambiguous_entry_ids, list_of(:string))
      field(:station_calendar_direction, :string)
      field(:station_calendar_directions, list_of(:string))
      field(:station_calendar_entry_ambiguous, :boolean)
      field(:station_calendar_provider_entry_id, :string)
      field(:station_calendar_provider_entry_ids, list_of(:string))
      field(:station_calendar_provider_id, :string)
      field(:station_calendar_provider_ids, list_of(:string))
      field(:station_calendar_reservation_id, :string)
      field(:station_calendar_reservation_ids, list_of(:string))
      field(:station_calendar_reservation_status, :string)
      field(:station_calendar_reservation_statuses, list_of(:string))

      field(:station_calendar_reserved_by, :json_term,
        schema: %{"type" => ["string", "array"], "items" => %{"type" => "string"}}
      )

      field(:station_calendar_reserved_bys, list_of(:string))
      field(:station_calendar_trust_boundary_status, :string)
      field(:station_calendar_trust_boundary_statuses, list_of(:string))
      field(:station_contention_status, :string)
      field(:station_contention_statuses, list_of(:string))
      field(:station_id, :string)
      field(:station_ids, list_of(:string))
      field(:station_reservation_expires_at_s, :number)
      field(:station_reservation_id, :string)
      field(:station_reservation_ids, list_of(:string))
      field(:station_reservation_match_status, :string)
      field(:station_reservation_match_statuses, list_of(:string))
      field(:station_reservation_status, :string)
      field(:station_reservation_statuses, list_of(:string))
      field(:station_reserved_by, :string)
      field(:station_reserved_bys, list_of(:string))
      field(:status, :string)
      field(:statuses, list_of(:string))
      field(:suppressed_reason, :string)
      field(:suppressed_reasons, list_of(:string))
      field(:target_id, :string)
      field(:target_ids, list_of(:string))
      field(:timeline_integrity_issue_type, :string)
      field(:timeline_integrity_issue_types, list_of(:string))
      field(:timeline_integrity_status, :string)
      field(:timeline_integrity_statuses, list_of(:string))
      field(:total_contact_duration_s, :number)
      field(:total_contact_duration_s_min, :number, min: 0)
      field(:transition_decision, :string)
      field(:transition_decisions, list_of(:string))
      field(:trust_boundaries, list_of(:string))
      field(:trust_boundary, :string)
    end
  end

  field(:description, :string)
  field(:provenance, :map)
  field(:assumptions, :map)

  # The items enum is a static copy of `Policy.capabilities().known_limits` (pinned by
  # `PolicyBundleSpecTest`); keeping the exported schema free of `const` while the bridged
  # validator reports a mismatch at `$.model_limits`.
  field(:model_limits, list_of(:string),
    schema: %{
      "items" => %{
        "type" => "string",
        "enum" => [
          "artifact_classification_only",
          "no_command_execution",
          "no_schedule_mutation",
          "no_external_authority_lookup",
          "no_multi_step_workflow_execution"
        ]
      }
    }
  )

  def semantic_checks(artifact, path) do
    __MODULE__.Checks.validate(
      [],
      path,
      artifact,
      Orbital.Governance.Policy.model_limits(),
      Orbital.Governance.Contracts.PolicyFieldGroups.action_rule()
    )
  end
end
