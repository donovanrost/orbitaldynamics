defmodule Orbital.CampaignEvidence.Families.RiskContext.Declarations.Timeline do
  @moduledoc """
  The risk-context declarations of the timeline families (see
  `Orbital.CampaignEvidence.Families.RiskContext.Declarations`).
  """

  @declarations [
    timeline_activity_lifecycle_state: %{
      prefix: "timeline_activity_lifecycle_state_",
      match: [
        %{"type" => "timeline_activity_lifecycle_state_review"},
        %{"feedback_scope" => "timeline_activity_lifecycle_state"}
      ],
      fields:
        ~w(activity_ids timeline_ids) ++
          [
            {"planned_activity_ids", "planned_activity_id"},
            {"realized_activity_ids", "realized_activity_id"},
            {"planned_timeline_ids", "planned_timeline_id"},
            {"realized_timeline_ids", "realized_timeline_id"},
            {"transition_decisions", "transition_decision"},
            {"status_transition_decisions", "status_transition_decision"},
            {"approval_transition_decisions", "approval_transition_decision"},
            {"review_required_values", "review_required"}
          ] ++
          ~w(requires_operator_review_values) ++
          [
            {"required_operator_actions",
             ["required_operator_action", "required_operator_actions"]},
            {"operator_action_reasons", ["operator_action_reasons"]},
            {"import_actions", "import_action"}
          ] ++
          ~w(invalid_activity_input_values invalid_activity_input_count_values) ++
          [
            {"invalid_activity_input_reasons", ["invalid_activity_input_reasons"]},
            {"planned_statuses", "planned_status"}
          ] ++
          ~w(realized_statuses) ++
          [
            {"planned_status_categories", "planned_status_category"},
            {"realized_status_categories", "realized_status_category"},
            {"planned_approval_statuses", "planned_approval_status"},
            {"realized_approval_statuses", "realized_approval_status"},
            {"planned_approval_categories", "planned_approval_category"},
            {"realized_approval_categories", "realized_approval_category"},
            {"planned_locked_values", "planned_locked"},
            {"realized_locked_values", "realized_locked"},
            {"planned_executed_values", "planned_executed"},
            {"realized_executed_values", "realized_executed"},
            {"status_transitions", "status_transition"},
            {"approval_transitions", "approval_transition"},
            {"planned_protection_decisions", "planned_protection_decision"},
            {"realized_protection_decisions", "realized_protection_decision"}
          ] ++
          ~w(feedback_sources feedback_scopes feedback_keys trust_boundaries derivation_reasons assumption_maps)
    },
    timeline_activity_precondition: %{
      prefix: "timeline_activity_precondition_",
      match: [
        %{"type" => "timeline_activity_precondition_review"},
        %{"feedback_scope" => "timeline_activity_precondition"}
      ],
      fields:
        ~w(activity_ids timeline_ids) ++
          [
            {"activity_types", "activity_type"},
            {"statuses", "precondition_status"},
            {"blocked_count_values", "blocked_precondition_count"},
            {"review_count_values", "review_precondition_count"},
            {"blocked_types", ["blocked_precondition_types"]},
            {"review_types", ["review_precondition_types"]}
          ] ++
          ~w(dependency_activity_ids dependency_timeline_ids exclusive_with_activity_ids exclusive_with_timeline_ids) ++
          [
            {"duplicate_dependency_activity_ids", ["duplicate_dependency_activity_ids"]},
            {"duplicate_dependency_timeline_ids", ["duplicate_dependency_timeline_ids"]},
            {"duplicate_exclusivity_activity_ids", ["duplicate_exclusivity_activity_ids"]},
            {"duplicate_exclusivity_timeline_ids", ["duplicate_exclusivity_timeline_ids"]},
            {"allow_overlap_values", "allow_overlap"}
          ] ++
          ~w(invalid_activity_input_values invalid_activity_input_reasons required_operator_actions requires_operator_review_values feedback_sources feedback_scopes feedback_keys trust_boundaries derivation_reasons assumption_maps)
    },
    timeline_dependency_impact: %{
      prefix: "timeline_dependency_impact_",
      match: [
        %{"type" => "timeline_dependency_impact"},
        %{"feedback_scope" => "timeline_dependency_impact"}
      ],
      fields:
        ~w(activity_ids timeline_ids) ++
          [{"scopes", "dependency_impact_scope"}, {"statuses", "dependency_impact_status"}] ++
          ~w(required_operator_actions operator_action_reasons dependency_activity_ids dependency_timeline_ids exclusive_with_activity_ids exclusive_with_timeline_ids) ++
          [
            {"impacted_dependency_activity_ids", ["impacted_dependency_activity_ids"]},
            {"impacted_dependency_timeline_ids", ["impacted_dependency_timeline_ids"]},
            {"impacted_exclusive_with_activity_ids", ["impacted_exclusive_with_activity_ids"]},
            {"impacted_exclusive_with_timeline_ids", ["impacted_exclusive_with_timeline_ids"]}
          ] ++
          ~w(feedback_sources feedback_scopes feedback_keys trust_boundaries derivation_reasons)
    },
    timeline_integrity: %{
      prefix: "timeline_integrity_",
      match: [
        %{["type", "risk_type"] => "timeline_integrity_issue"},
        %{"feedback_scope" => "timeline_integrity"}
      ],
      fields:
        ~w(risk_types activity_ids timeline_ids) ++
          [
            {"statuses", "timeline_integrity_status"},
            {"issue_count_values", "timeline_integrity_issue_count"},
            {"issue_types", ["timeline_integrity_issue_types"]},
            {"issue_maps", "timeline_integrity_issues"},
            {"missing_dependency_activity_ids", ["missing_dependency_activity_ids"]},
            {"missing_dependency_timeline_ids", ["missing_dependency_timeline_ids"]},
            {"dependency_cycle_activity_ids", ["dependency_cycle_activity_ids"]},
            {"dependency_cycle_timeline_ids", ["dependency_cycle_timeline_ids"]},
            {"dependency_order_violation_activity_ids",
             ["dependency_order_violation_activity_ids"]},
            {"dependency_order_violation_timeline_ids",
             ["dependency_order_violation_timeline_ids"]},
            {"exclusivity_violation_activity_ids", ["exclusivity_violation_activity_ids"]},
            {"exclusivity_violation_timeline_ids", ["exclusivity_violation_timeline_ids"]},
            {"exclusivity_violation_groups", "exclusivity_violation_group"}
          ] ++
          ~w(required_operator_actions feedback_sources feedback_scopes feedback_keys trust_boundaries derivation_reasons)
    },
    timeline_lifecycle_state: %{
      prefix: "timeline_lifecycle_state_",
      match: [
        %{"type" => "timeline_lifecycle_state_review"},
        %{"feedback_scope" => "timeline_lifecycle_state"}
      ],
      fields:
        [
          {"statuses", "timeline_lifecycle_state_status"},
          {"planned_activity_count_values", "planned_activity_count"},
          {"realized_activity_count_values", "realized_activity_count"},
          {"row_count_values", "row_count"},
          {"recordable_count_values", "recordable_count"},
          {"preserved_count_values", "preserved_count"},
          {"review_required_count_values", "review_required_count"},
          {"duplicate_identity_count_values", "duplicate_timeline_identity_count"}
        ] ++
          ~w(invalid_activity_input_count_values) ++
          [
            {"transition_decision_count_maps", "transition_decision_counts"},
            {"required_operator_action_count_maps", "required_operator_action_counts"},
            {"operator_action_reason_count_maps", "operator_action_reason_counts"},
            {"import_action_count_maps", "import_action_counts"},
            {"planned_status_category_count_maps", "planned_status_category_counts"},
            {"realized_status_category_count_maps", "realized_status_category_counts"},
            {"status_transition_category_count_maps", "status_transition_category_counts"},
            {"approval_transition_category_count_maps", "approval_transition_category_counts"},
            {"recordable_timeline_ids", ["recordable_timeline_ids"]},
            {"preserved_timeline_ids", ["preserved_timeline_ids"]}
          ] ++
          ~w(review_timeline_ids) ++
          [
            {"review_activity_ids", ["review_activity_ids"]},
            {"invalid_activity_input_ids", ["invalid_activity_input_ids"]},
            {"review_timeline_ids_by_required_operator_action",
             "review_timeline_ids_by_required_operator_action"},
            {"review_timeline_ids_by_operator_action_reason",
             "review_timeline_ids_by_operator_action_reason"},
            {"review_timeline_ids_by_status_transition_category",
             "review_timeline_ids_by_status_transition_category"},
            {"review_timeline_ids_by_approval_transition_category",
             "review_timeline_ids_by_approval_transition_category"}
          ] ++
          ~w(required_operator_actions requires_operator_review_values feedback_sources feedback_scopes feedback_keys trust_boundaries derivation_reasons assumption_maps)
    },
    timeline_preservation: %{
      prefix: "timeline_preservation_",
      match: [
        %{"type" => "timeline_preservation_review"},
        %{"feedback_scope" => "timeline_preservation"}
      ],
      fields:
        ~w(activity_ids timeline_ids) ++
          [
            {"statuses", "timeline_preservation_status"},
            {"requires_preservation_values", "requires_preservation"}
          ] ++
          ~w(requires_operator_review_values) ++
          [
            {"protection_decisions", "protection_decision"},
            {"protection_categories", "protection_category"},
            {"protection_reasons", "protection_reason"},
            {"preserve_activity_count_values", "preserve_activity_count"},
            {"review_change_activity_count_values", "review_change_activity_count"},
            {"sensitive_activity_count_values", "preservation_sensitive_activity_count"},
            {"preserve_activity_ids", ["preserve_activity_ids"]},
            {"preserve_timeline_ids", ["preserve_timeline_ids"]},
            {"review_change_activity_ids", ["review_change_activity_ids"]},
            {"review_change_timeline_ids", ["review_change_timeline_ids"]},
            {"sensitive_activity_ids", ["preservation_sensitive_activity_ids"]},
            {"sensitive_timeline_ids", ["preservation_sensitive_timeline_ids"]}
          ] ++
          ~w(invalid_activity_input_values invalid_activity_input_reasons required_operator_actions feedback_sources feedback_scopes feedback_keys trust_boundaries derivation_reasons assumption_maps)
    },
    timeline_publication: %{
      prefix: "timeline_publication_",
      match: [
        %{"type" => "timeline_publication_pressure"},
        %{"feedback_scope" => "timeline_publication"}
      ],
      fields:
        [
          {"ids", "publication_id"},
          {"sequences", "publication_sequence"},
          {"statuses", "publication_status"},
          {"downstream_invalidation_statuses", "downstream_invalidation_status"},
          {"dependency_impact_statuses", "dependency_impact_status"},
          {"source_artifact_ids", "source_artifact_id"},
          {"source_artifact_types", "source_artifact_type"},
          {"authorities", "publication_authority"},
          {"supersedes_artifact_ids", ["supersedes_artifact_ids"]},
          {"downstream_product_ids", ["downstream_product_ids"]},
          {"invalidated_downstream_product_ids", ["invalidated_downstream_product_ids"]},
          {"downstream_invalidation_reason_count_maps", "downstream_invalidation_reason_counts"},
          {"downstream_invalidation_reasons", ["downstream_invalidation_reasons"]},
          {"invalidated_downstream_product_ids_by_reason",
           "invalidated_downstream_product_ids_by_reason"},
          {"dependency_impact_row_count_values", "dependency_impact_row_count"},
          {"timeline_diff_row_count_values", "timeline_diff_row_count"},
          {"timeline_diff_changed_count_values", "timeline_diff_changed_count"},
          {"timeline_diff_review_required_count_values", "timeline_diff_review_required_count"},
          {"changed_field_count_maps", "changed_field_counts"}
        ] ++
          ~w(changed_fields) ++
          [{"changed_timeline_ids", ["changed_timeline_ids"]}] ++
          ~w(review_timeline_ids) ++
          [{"timeline_ids_by_changed_field", "timeline_ids_by_changed_field"}] ++
          ~w(feedback_sources feedback_scopes feedback_keys trust_boundaries derivation_reasons assumption_maps)
    }
  ]

  @doc "The `{family, declaration}` pairs (fields still carry bare vocabulary names)."
  @spec table() :: [{atom(), map()}]
  def table, do: @declarations
end
