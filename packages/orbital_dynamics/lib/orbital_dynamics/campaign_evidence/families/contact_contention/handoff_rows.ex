defmodule OrbitalDynamics.CampaignEvidence.Families.ContactContention.HandoffRows do
  @moduledoc "The Cadence import manifest row of a contact contention review row."

  alias OrbitalDynamics.CampaignEvidence.Families.HandoffRows
  alias OrbitalDynamics.CadenceImport.StationCalendarContextFields

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    %{
      computed:
        HandoffRows.header("contact_contention", nil, nil, has_import: false) ++
          [
            {"import_status",
             {:call, :adapter_import_status,
              [{:const, "present"}, {:default, "approval_status", "operator_review_required"}]}},
            {"contact_result", {:call, :provider_result_artifact_value, ["contact_result"]}},
            {"command_result", {:call, :provider_result_artifact_value, ["command_result"]}},
            {"cadence_import_status", {:const, "not_applicable"}},
            {"import_action", {:fun, &import_action/1}}
          ],
      passthrough: [
        "source",
        "subject_id",
        "required_operator_action",
        "resource_scope",
        "ground_station_id",
        "ground_station_ids",
        "spacecraft_id",
        "spacecraft_ids",
        "starts_at_s",
        "ends_at_s",
        "direction",
        "directions",
        "contact_count",
        "contention_window_s",
        "total_contact_duration_s",
        "overlap_duration_s",
        "max_concurrent_contacts",
        "overlap_contact_pair_count",
        "contact_id",
        "contact_ids",
        "duplicate_contact_ids",
        "duplicate_contact_id_count",
        "duplicate_contact_candidate_count",
        "source_contact_candidates",
        "contact_success",
        "contact_success_factor",
        "contact_success_factor_source",
        "command_success",
        "command_success_factor",
        "command_success_factor_source",
        "actual_throughput_mb",
        "actual_data_rate_throughput_derivations",
        "source_window_ids",
        "scenario_ids",
        "selected_contact_id",
        "selected_contact_ids",
        "selected_priority",
        "selected_priority_source",
        "deferred_contact_ids",
        "review_contact_ids",
        "deferred_contact_priorities",
        "candidate_count",
        "selection_reason",
        "resolution_selection_rule",
        "resolution_priority_fields",
        "requested_priority_fields",
        "priority_field_evidence_counts",
        "priority_fields_without_numeric_evidence_count",
        "priority_fields_without_numeric_evidence",
        "resolution_priority_override_count",
        "resolution_priority_override_contact_ids",
        "ignored_priority_override_count",
        "ignored_priority_override_keys",
        "ignored_priority_override_contact_ids",
        "ignored_priority_override_input",
        "resolution_tie_breakers",
        "requested_selection_rule",
        "ignored_tie_breakers",
        "ignored_policy_input",
        "policy_warnings",
        "resolution_status",
        "resolution_issue",
        "capacity_pack_required_capacity_fraction",
        "capacity_pack_selected_required_capacity_fraction",
        "capacity_pack_deferred_required_capacity_fraction",
        "capacity_pack_required_capacity_fraction_by_status",
        "capacity_pack_required_capacity_fraction_by_ground_station_id",
        "required_capacity_fraction_source_counts",
        "source_summary_model",
        "source_summary_schema_contract",
        "source_summary_source",
        "source_artifact_type",
        "schema_contract",
        "duplicate_contact_candidates",
        "operator_action_reason",
        "invalid_contact_input",
        "invalid_contact_input_reason",
        "requirement_type",
        "required_authority",
        "policy_bundle_id",
        "rule_id",
        "escalation_level",
        "escalation_queue",
        "escalation_role",
        "sla_s",
        "approval_requirements",
        "approval_rule_matches",
        "source_policy_decision",
        "source_policy_escalation",
        "source_contention_group",
        "source_invalid_contact_input",
        "source_contact_contention_resolution_summary",
        "source_recommendation"
      ],
      merge: [
        {:merge_env_fun, fn row, _env -> Map.take(row, StationCalendarContextFields.all()) end}
      ]
    }
  end

  defp import_action(%{"review_type" => "contact_contention_recommendation"}),
    do: "review_contact_contention_resolution"

  defp import_action(_row), do: "review_contact_contention"
end
