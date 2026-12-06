defmodule Orbital.Review.Families.ContactIntent.ReviewRows do
  @moduledoc """
  The operator review row of the contact intent family (see `Orbital.Lineage.Rows`). The caller binds the
  values its preamble computed: requirement, rule_match, policy_decision, policy_escalation, scheduler_handoff, action, subject_id.
  """

  import Orbital.Review.Families.Support.RowSupport, only: [non_empty_map: 1, review_id: 1]

  @doc "The row spec."
  def spec do
    %{
      computed: [
        {"id",
         {:env_fun,
          fn _row, env ->
            review_id(["contact_intent_review", env.bound.subject_id, env.index])
          end}},
        {"review_type", {:const, "contact_intent_review"}},
        {"source", {:env, :source}},
        {"subject_id", {:bound, :subject_id}},
        {"contact_id", {:first, ["contact_id", "id"]}},
        {"contact_result",
         {:env_fun,
          fn row, _env ->
            Orbital.Review.Families.ContactIntent.OperatorPackage.provider_result_artifact_value(
              row["contact_result"]
            )
          end}},
        {"command_result",
         {:env_fun,
          fn row, _env ->
            Orbital.Review.Families.ContactIntent.OperatorPackage.provider_result_artifact_value(
              row["command_result"]
            )
          end}},
        {"scheduler_handoff_status",
         {:first, [{:from, :scheduler_handoff, "status"}, {:const, "present"}]}},
        {"scheduler_handoff_type",
         {:first,
          [{:from, :scheduler_handoff, "type"}, {:from, :scheduler_handoff, "activity_type"}]}},
        {"scheduler_handoff_id",
         {:first, [{:from, :scheduler_handoff, "id"}, {:from, :scheduler_handoff, "external_id"}]}},
        {"scheduler_handoff_contract",
         {:first,
          [
            {:from, :scheduler_handoff, "contract"},
            {:from, :scheduler_handoff, "schema_contract"}
          ]}},
        {"has_scheduler_handoff",
         {:env_fun, fn row, _env -> row["scheduler_handoff"] != nil end}},
        {"action", {:bound, :action}},
        {"required_operator_action", {:bound, :action}},
        {"approval_status", {:first, ["approval_status", {:const, "operator_review_required"}]}},
        {"policy_bundle_id",
         {:first,
          [
            {:from, :requirement, "policy_bundle_id"},
            {:from, :policy_decision, "policy_bundle_id"}
          ]}},
        {"rule_id",
         {:first,
          [
            {:from, :requirement, "rule_id"},
            {:from, :rule_match, "rule_id"},
            {:from, :policy_escalation, "rule_id"}
          ]}},
        {"required_authority",
         {:first,
          [
            {:from, :requirement, "required_authority"},
            {:from, :rule_match, "required_authority"},
            {:from, :policy_escalation, "required_authority"}
          ]}},
        {"escalation_level",
         {:first,
          [
            {:from, :rule_match, "escalation_level"},
            {:from, :policy_escalation, "escalation_level"}
          ]}},
        {"escalation_queue",
         {:first,
          [
            {:from, :rule_match, "escalation_queue"},
            {:from, :policy_escalation, "escalation_queue"}
          ]}},
        {"escalation_role",
         {:first,
          [
            {:from, :rule_match, "escalation_role"},
            {:from, :policy_escalation, "escalation_role"}
          ]}},
        {"sla_s",
         {:first, [{:from, :rule_match, "sla_s"}, {:from, :policy_escalation, "sla_s"}]}},
        {"requirement_type", {:from, :requirement, "requirement_type"}},
        {"reason",
         {:first,
          [
            {:from, :requirement, "reason"},
            {:const, "contact row requires policy review before import"}
          ]}},
        {"source_policy_decision", "policy_decision"},
        {"source_policy_escalation",
         {:env_fun, fn _row, env -> non_empty_map(env.bound.policy_escalation) end}},
        {"source_contact_intent", :row}
      ],
      passthrough: ~w(
        activity_id activity_type timeline_id timeline_identity activity_context
        scenario_id spacecraft_id ground_station_id direction starts_at_s ends_at_s
        estimated_throughput_mb station_availability capacity_fraction
        capacity_fraction_min capacity_fraction_max required_capacity_fraction
        required_capacity_fraction_source capacity_pack_required_capacity_fraction
        capacity_pack_contact_ids contact_ids source_summary_model
        source_summary_schema_contract source_summary_source source_artifact_type
        schema_contract station_contention_status station_calendar_entry_id
        station_calendar_directions station_calendar_status
        station_calendar_overlap_count station_calendar_overlap_entry_ids
        station_calendar_overlap_availabilities station_calendar_entry_ambiguous
        station_calendar_ambiguous_entry_count station_calendar_ambiguous_entry_ids
        station_calendar_reservation_overlap_count station_calendar_reservation_ids
        station_calendar_reserved_by station_calendar_reservation_statuses
        station_calendar_reservation_expires_at_s station_calendar_trust_boundary_status
        trust_boundary provenance source_station_calendar_entry
        source_station_calendar_overlaps station_reservation_id
        station_reservation_expires_at_s station_reserved_by station_reservation_status
        station_reservation_match_status schedule_conflict_status contact_success
        contact_success_factor contact_success_factor_source command_success
        command_success_factor command_success_factor_source dependency_activity_ids
        dependency_timeline_ids exclusive_with_activity_ids exclusive_with_timeline_ids
        source_window_id invalid_activity_input invalid_activity_input_reason
        source_activity approval_requirements approval_rule_matches
        source_contact_intent_summary
      )
    }
  end
end
