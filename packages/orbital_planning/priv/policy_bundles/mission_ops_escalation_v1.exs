%{
  "approval_policy" => %{
    "action_rules" => [
      %{
        "classification" => "operator_review_required",
        "escalation_level" => "shift_lead",
        "escalation_queue" => "mission_operations",
        "escalation_role" => "command_authority",
        "id" => "command_authority_escalation",
        "reason" => "command and health-review boundaries require command authority review",
        "required_authority" => "command_authority",
        "requirement_types" => ["command_review", "health_check_review"],
        "sla_s" => 900
      },
      %{
        "classification" => "operator_review_required",
        "escalation_level" => "ops_lead",
        "escalation_queue" => "ground_network",
        "escalation_role" => "contact_scheduler",
        "id" => "contact_execution_coordination",
        "reason" => "contact execution changes require ground-network coordination",
        "required_authority" => "contact_schedule_authority",
        "requirement_types" => ["contact_schedule_change", "downstream_window_review"],
        "sla_s" => 1800
      },
      %{
        "classification" => "operator_review_required",
        "escalation_level" => "ops_lead",
        "escalation_queue" => "ground_network",
        "escalation_role" => "contact_scheduler",
        "id" => "reserved_station_contact_escalation",
        "reason" => "contacts overlapping declared reserved station time require ground-network authority review",
        "required_authority" => "contact_schedule_authority",
        "sla_s" => 600,
        "station_contention_statuses" => ["reserved_overlap"]
      },
      %{
        "activity_types" => ["contact_contention", "contact_contention_resolution"],
        "classification" => "operator_review_required",
        "escalation_level" => "ops_lead",
        "escalation_queue" => "ground_network_priority",
        "escalation_role" => "contact_scheduler",
        "id" => "high_overlap_contact_contention_escalation",
        "max_concurrent_contacts_min" => 3,
        "overlap_contact_pair_count_min" => 3,
        "overlap_duration_s_min" => 60.0,
        "reason" => "high-overlap contact contention requires priority contact-schedule authority review",
        "required_authority" => "contact_schedule_authority",
        "sla_s" => 600
      },
      %{
        "actions" => ["approve_strategic_addition"],
        "classification" => "operator_review_required",
        "escalation_level" => "planning_lead",
        "escalation_queue" => "mission_planning",
        "escalation_role" => "mission_planner",
        "id" => "strategic_priority_escalation",
        "reason" => "strategic additions require mission-planning authority review",
        "required_authority" => "mission_planning_authority",
        "sla_s" => 3600
      },
      %{
        "classification" => "blocked_by_policy",
        "escalation_level" => "flight_director",
        "escalation_queue" => "mission_operations",
        "escalation_role" => "flight_director",
        "id" => "downlink_loss_director_escalation",
        "reason" => "no viable downlink requires flight-director escalation before execution",
        "required_authority" => "flight_director",
        "risk_types" => ["no_viable_downlink"],
        "sla_s" => 300
      }
    ],
    "auto_approvable_approval_count_limit" => 0,
    "auto_approvable_risk_limit" => 0,
    "blocked_risk_types" => ["spacecraft_degraded_unprotected", "no_viable_downlink"],
    "operator_review_risk_limit" => 2
  },
  "description" => "Classify common mission-operations authority boundaries with artifact-only escalation metadata.",
  "id" => "mission_ops_escalation_v1",
  "schema_contract" => "policy_bundle.v1"
}
