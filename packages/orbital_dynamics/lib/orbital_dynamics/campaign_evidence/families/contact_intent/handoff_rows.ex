defmodule OrbitalDynamics.CampaignEvidence.Families.ContactIntent.HandoffRows do
  @moduledoc "The Cadence import manifest row of a contact intent review row."

  alias OrbitalDynamics.CampaignEvidence.Families.HandoffRows
  alias OrbitalDynamics.CampaignEvidence.Families.PolicyFields

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    %{
      computed:
        HandoffRows.header("contact_intent", "review_contact_intent", "present") ++
          [
            {"contact_result", {:call, :provider_result_artifact_value, ["contact_result"]}},
            {"command_result", {:call, :provider_result_artifact_value, ["command_result"]}},
            {"has_cadence_import",
             {:call, :cadence_import_present,
              [:row, {:default, "cadence_import_status", "present"}]}},
            {"contact_intent_gate", {:const, "contact_intent_policy"}},
            {"contact_intent_gate_status",
             {:default, "approval_status", "operator_review_required"}},
            {"requirement_type",
             {:first, ["requirement_type", {:from, :requirement, "requirement_type"}]}},
            {"required_authority",
             {:first,
              [
                "required_authority",
                {:from, :requirement, "required_authority"},
                {:from, :rule_match, "required_authority"},
                {:from, :policy_escalation, "required_authority"}
              ]}},
            {"policy_bundle_id",
             {:first,
              [
                "policy_bundle_id",
                {:from, :requirement, "policy_bundle_id"},
                {:from, :policy_decision, "policy_bundle_id"}
              ]}},
            {"rule_id",
             {:first,
              [
                "rule_id",
                {:from, :requirement, "rule_id"},
                {:from, :rule_match, "rule_id"},
                {:from, :policy_escalation, "rule_id"}
              ]}},
            {"escalation_level",
             {:first,
              [
                "escalation_level",
                {:from, :rule_match, "escalation_level"},
                {:from, :policy_escalation, "escalation_level"}
              ]}},
            {"escalation_queue",
             {:first,
              [
                "escalation_queue",
                {:from, :rule_match, "escalation_queue"},
                {:from, :policy_escalation, "escalation_queue"}
              ]}},
            {"escalation_role",
             {:first,
              [
                "escalation_role",
                {:from, :rule_match, "escalation_role"},
                {:from, :policy_escalation, "escalation_role"}
              ]}},
            {"sla_s",
             {:first,
              ["sla_s", {:from, :rule_match, "sla_s"}, {:from, :policy_escalation, "sla_s"}]}},
            {"import_activity_context",
             {:call, :normalize_provider_result_artifact_fields,
              [{:call, :generic_review_activity_context, [:row]}]}},
            {"source_policy_escalation", {:non_empty, {:bound, :policy_escalation}}}
          ],
      passthrough: [
        "subject_id",
        "branch_id",
        "activity_id",
        "contact_id",
        "timeline_id",
        "scenario_id",
        "spacecraft_id",
        "activity_type",
        "direction",
        "ground_station_id",
        "starts_at_s",
        "ends_at_s",
        "estimated_throughput_mb",
        "station_availability",
        "capacity_fraction",
        "capacity_fraction_min",
        "capacity_fraction_max",
        "required_capacity_fraction",
        "required_capacity_fraction_source",
        "capacity_pack_required_capacity_fraction",
        "capacity_pack_contact_ids",
        "contact_ids",
        "source_summary_model",
        "source_summary_schema_contract",
        "source_summary_source",
        "source_artifact_type",
        "schema_contract",
        "station_contention_status",
        "station_calendar_entry_id",
        "station_calendar_directions",
        "station_calendar_status",
        "station_calendar_overlap_count",
        "station_calendar_overlap_entry_ids",
        "station_calendar_overlap_availabilities",
        "station_calendar_entry_ambiguous",
        "station_calendar_ambiguous_entry_count",
        "station_calendar_ambiguous_entry_ids",
        "station_calendar_reservation_overlap_count",
        "station_calendar_reservation_ids",
        "station_calendar_reserved_by",
        "station_calendar_reservation_statuses",
        "station_calendar_reservation_expires_at_s",
        "station_calendar_trust_boundary_status",
        "trust_boundary",
        "provenance",
        "source_station_calendar_entry",
        "source_station_calendar_overlaps",
        "station_reservation_id",
        "station_reservation_expires_at_s",
        "station_reserved_by",
        "station_reservation_status",
        "station_reservation_match_status",
        "schedule_conflict_status",
        "contact_success",
        "contact_success_factor",
        "contact_success_factor_source",
        "command_success",
        "command_success_factor",
        "command_success_factor_source",
        "dependency_activity_ids",
        "dependency_timeline_ids",
        "exclusive_with_activity_ids",
        "exclusive_with_timeline_ids",
        "source_window_id",
        "invalid_activity_input",
        "invalid_activity_input_reason",
        "source_activity",
        "cadence_import_type",
        "cadence_import_id",
        "cadence_import_contract",
        "required_operator_action",
        "reason",
        "approval_requirements",
        "approval_rule_matches",
        "timeline_identity",
        "source_policy_decision",
        "source_contact_intent_summary",
        "source_contact_intent"
      ],
      bind: &PolicyFields.handoff_bound/1
    }
  end
end
