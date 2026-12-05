defmodule OrbitalDynamics.CampaignEvidence.Families.Suppression.HandoffRows do
  @moduledoc "The Cadence import manifest row of a suppression review row."

  alias OrbitalDynamics.CampaignEvidence.Families.HandoffRows
  alias OrbitalDynamics.CampaignEvidence.Families.PolicyFields

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec(type) do
    %{
      computed:
        HandoffRows.header("#{type}_suppression", "review_#{type}_suppression", "present",
          has_import: false
        ) ++
          [
            {"contact_result", {:call, :provider_result_artifact_value, ["contact_result"]}},
            {"command_result", {:call, :provider_result_artifact_value, ["command_result"]}},
            {"requirement_type",
             {:first, ["requirement_type", {:from, :requirement, "requirement_type"}]}},
            {"required_authority",
             {:first,
              [
                "required_authority",
                {:from, :requirement, "required_authority"},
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
            {"source_policy_escalation", {:non_empty, {:bound, :policy_escalation}}}
          ],
      passthrough: [
        "subject_id",
        "branch_id",
        "activity_id",
        "base_candidate_id",
        "activity_type",
        "scenario_id",
        "spacecraft_id",
        "target_id",
        "ground_station_id",
        "direction",
        "starts_at_s",
        "ends_at_s",
        "source_window_id",
        "contact_success",
        "contact_success_factor",
        "contact_success_factor_source",
        "command_success",
        "command_success_factor",
        "command_success_factor_source",
        "station_availability",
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
        "provider_counteroffer_id",
        "provider_counteroffer_status",
        "provider_counteroffer_negotiation_state",
        "provider_counteroffer_reason_code",
        "provider_counteroffer_cost_delta",
        "provider_counteroffer_lock_deadline_s",
        "provider_counteroffer_starts_at_s",
        "provider_counteroffer_ends_at_s",
        "provider_counteroffer_start_delta_s",
        "provider_counteroffer_end_delta_s",
        "provider_counteroffer_duration_delta_s",
        "station_contention_status",
        "station_reservation_id",
        "station_reservation_expires_at_s",
        "station_reserved_by",
        "station_reservation_status",
        "station_reservation_match_status",
        "duplicate_suppressed_candidate_id_collision",
        "duplicate_suppressed_candidate_index",
        "duplicate_suppressed_candidate_count",
        "invalid_candidate_input",
        "invalid_candidate_input_reason",
        "source_candidate",
        "invalid_contact_input",
        "invalid_contact_input_reason",
        "invalid_resource_summary_input",
        "invalid_resource_summary_input_reason",
        "resource_source_quality",
        "resource_trust_boundary",
        "resource_trust_boundary_status",
        "resource_provenance",
        "resource_blocking_dimension",
        "fuel_margin",
        "thermal_margin_c",
        "power_margin",
        "storage_margin",
        "downlink_margin",
        "spacecraft_available",
        "payload_available",
        "antenna_available",
        "degraded",
        "mode",
        "incompatible_activity_types",
        "suppressed_activity_types",
        "suppressed_reason",
        "required_operator_action",
        "reason",
        "approval_requirements",
        "approval_rule_matches",
        "source_contact_candidate",
        "source_contact_suppression",
        "source_resource_suppression",
        "source_resource_summary",
        "source_station_calendar_entry",
        "source_station_calendar_overlaps",
        "source_policy_decision"
      ],
      bind: &PolicyFields.handoff_bound/1
    }
  end
end
