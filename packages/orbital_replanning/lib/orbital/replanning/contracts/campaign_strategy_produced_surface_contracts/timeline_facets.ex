defmodule Orbital.Replanning.Contracts.CampaignStrategyProducedSurfaceContracts.TimelineFacets do
  @moduledoc """
  Replay rules of `campaign_strategy.v4` for the timeline facets of the branch comparison event summary (lifecycle state, publication, preconditions, dependency impact, integrity and preservation).
  """

  import Orbital.Replanning.Contracts.CampaignStrategyProducedSurfaceContracts.Support

  @branch_comparison_timeline_integrity_fields [
    {"branch_timeline_integrity_activity_ids", "activity_id"},
    {"branch_timeline_integrity_timeline_ids", "timeline_id"},
    {"branch_missing_dependency_activity_ids", "missing_dependency_activity_ids"},
    {"branch_missing_dependency_timeline_ids", "missing_dependency_timeline_ids"},
    {"branch_dependency_cycle_activity_ids", "dependency_cycle_activity_ids"},
    {"branch_dependency_cycle_timeline_ids", "dependency_cycle_timeline_ids"},
    {"branch_dependency_order_violation_activity_ids", "dependency_order_violation_activity_ids"},
    {"branch_dependency_order_violation_timeline_ids", "dependency_order_violation_timeline_ids"},
    {"branch_exclusivity_violation_activity_ids", "exclusivity_violation_activity_ids"},
    {"branch_exclusivity_violation_timeline_ids", "exclusivity_violation_timeline_ids"},
    {"branch_exclusivity_violation_groups", "exclusivity_violation_group"}
  ]
  @branch_comparison_timeline_dependency_impact_fields [
    {"branch_timeline_dependency_impact_activity_ids", "activity_id"},
    {"branch_timeline_dependency_impact_timeline_ids", "timeline_id"},
    {"branch_timeline_dependency_impact_scopes", "dependency_impact_scope"},
    {"branch_impacted_dependency_activity_ids", "impacted_dependency_activity_ids"},
    {"branch_impacted_dependency_timeline_ids", "impacted_dependency_timeline_ids"},
    {"branch_impacted_exclusive_with_activity_ids", "impacted_exclusive_with_activity_ids"},
    {"branch_impacted_exclusive_with_timeline_ids", "impacted_exclusive_with_timeline_ids"}
  ]
  @branch_comparison_timeline_publication_fields [
    {"branch_timeline_publication_ids", "publication_id", "publication_ids"},
    {"branch_timeline_publication_statuses", "publication_status", nil},
    {"branch_timeline_publication_source_artifact_ids", "source_artifact_id",
     "source_artifact_ids"},
    {"branch_timeline_publication_source_artifact_types", "source_artifact_type", nil},
    {"branch_timeline_publication_downstream_invalidation_statuses",
     "downstream_invalidation_status", nil},
    {"branch_timeline_publication_invalidated_downstream_product_ids",
     "invalidated_downstream_product_ids", "invalidated_downstream_product_ids"},
    {"branch_timeline_publication_downstream_invalidation_reasons",
     "downstream_invalidation_reasons", "downstream_invalidation_reasons"},
    {"branch_timeline_publication_dependency_impact_statuses", "dependency_impact_status", nil},
    {"branch_timeline_publication_impacted_source_activity_ids", "impacted_source_activity_ids",
     "impacted_source_activity_ids"},
    {"branch_timeline_publication_impacted_source_timeline_ids", "impacted_source_timeline_ids",
     "impacted_source_timeline_ids"},
    {"branch_timeline_publication_dependent_activity_ids", "dependent_activity_ids",
     "dependent_activity_ids"},
    {"branch_timeline_publication_dependent_timeline_ids", "dependent_timeline_ids",
     "dependent_timeline_ids"},
    {"branch_timeline_publication_changed_fields", "changed_fields", "changed_fields"},
    {"branch_timeline_publication_changed_timeline_ids", "changed_timeline_ids",
     "changed_timeline_ids"},
    {"branch_timeline_publication_review_timeline_ids", "review_timeline_ids",
     "review_timeline_ids"}
  ]
  @branch_comparison_timeline_lifecycle_state_value_fields [
    {"branch_timeline_lifecycle_state_statuses", "timeline_lifecycle_state_status", nil},
    {"branch_timeline_lifecycle_state_review_timeline_ids", "review_timeline_ids",
     "review_timeline_ids"},
    {"branch_timeline_lifecycle_state_review_activity_ids", "review_activity_ids",
     "review_activity_ids"},
    {"branch_timeline_lifecycle_state_invalid_activity_input_ids", "invalid_activity_input_ids",
     "invalid_activity_input_ids"}
  ]
  @branch_comparison_timeline_lifecycle_state_action_fields [
    {"branch_timeline_lifecycle_state_required_operator_actions",
     "required_operator_action_counts", ["none"]},
    {"branch_timeline_lifecycle_state_import_actions", "import_action_counts", []}
  ]
  @branch_comparison_timeline_activity_lifecycle_state_fields [
    {"branch_timeline_activity_lifecycle_state_activity_ids", ["activity_id"],
     ["activity_id", "activity_ids", "action_routing_activity_ids", "review_activity_ids"]},
    {"branch_timeline_activity_lifecycle_state_timeline_ids", ["timeline_id"],
     ["timeline_id", "timeline_ids", "action_routing_timeline_ids"]},
    {"branch_timeline_activity_lifecycle_state_transition_decisions", ["transition_decision"],
     ["transition_decision", "transition_decisions"]},
    {"branch_timeline_activity_lifecycle_state_required_operator_actions",
     ["required_operator_action", "required_operator_actions"],
     ["required_operator_action", "required_operator_actions", "required_operator_action_counts"]},
    {"branch_timeline_activity_lifecycle_state_import_actions", ["import_action"],
     ["import_action", "import_actions", "import_action_counts"]},
    {"branch_timeline_activity_lifecycle_state_invalid_activity_input_reasons",
     ["invalid_activity_input_reasons"], []},
    {"branch_timeline_activity_lifecycle_state_status_transition_categories", [],
     ["status_transition_categories"]},
    {"branch_timeline_activity_lifecycle_state_approval_transition_categories", [],
     ["approval_transition_categories"]}
  ]
  @branch_comparison_timeline_activity_precondition_fields [
    {"branch_timeline_activity_precondition_activity_ids", "activity_id"},
    {"branch_timeline_activity_precondition_timeline_ids", "timeline_id"},
    {"branch_timeline_activity_precondition_statuses", "precondition_status"},
    {"branch_timeline_activity_precondition_blocked_types", "blocked_precondition_types"},
    {"branch_timeline_activity_precondition_review_types", "review_precondition_types"},
    {"branch_timeline_activity_precondition_dependency_activity_ids", "dependency_activity_ids"},
    {"branch_timeline_activity_precondition_dependency_timeline_ids", "dependency_timeline_ids"},
    {"branch_timeline_activity_precondition_exclusive_with_activity_ids",
     "exclusive_with_activity_ids"},
    {"branch_timeline_activity_precondition_exclusive_with_timeline_ids",
     "exclusive_with_timeline_ids"},
    {"branch_timeline_activity_precondition_duplicate_dependency_activity_ids",
     "duplicate_dependency_activity_ids"},
    {"branch_timeline_activity_precondition_duplicate_dependency_timeline_ids",
     "duplicate_dependency_timeline_ids"},
    {"branch_timeline_activity_precondition_duplicate_exclusivity_activity_ids",
     "duplicate_exclusivity_activity_ids"},
    {"branch_timeline_activity_precondition_duplicate_exclusivity_timeline_ids",
     "duplicate_exclusivity_timeline_ids"},
    {"branch_timeline_activity_precondition_invalid_activity_input_reasons",
     "invalid_activity_input_reason"}
  ]
  @branch_comparison_timeline_preservation_fields [
    {"branch_timeline_preservation_activity_ids", "activity_id"},
    {"branch_timeline_preservation_timeline_ids", "timeline_id"},
    {"branch_timeline_preservation_statuses", "timeline_preservation_status"},
    {"branch_timeline_preservation_protection_decisions", "protection_decision"},
    {"branch_timeline_preservation_protection_categories", "protection_category"},
    {"branch_timeline_preservation_protection_reasons", "protection_reason"},
    {"branch_timeline_preservation_preserve_activity_ids", "preserve_activity_ids"},
    {"branch_timeline_preservation_preserve_timeline_ids", "preserve_timeline_ids"},
    {"branch_timeline_preservation_review_change_activity_ids", "review_change_activity_ids"},
    {"branch_timeline_preservation_review_change_timeline_ids", "review_change_timeline_ids"},
    {"branch_timeline_preservation_invalid_activity_input_reasons",
     "invalid_activity_input_reason"}
  ]

  def validate_branch_comparison_timeline_integrity_fields(issues, path, row, events) do
    validate_branch_comparison_filtered_event_fields(
      issues,
      path,
      row,
      events,
      "timeline_integrity_feedback",
      @branch_comparison_timeline_integrity_fields,
      "timeline-integrity"
    )
  end

  def validate_branch_comparison_timeline_dependency_impact_fields(
        issues,
        path,
        row,
        events
      ) do
    validate_branch_comparison_filtered_event_fields(
      issues,
      path,
      row,
      events,
      "timeline_dependency_impact_pressure",
      @branch_comparison_timeline_dependency_impact_fields,
      "timeline-dependency-impact"
    )
  end

  def validate_branch_comparison_timeline_publication_fields(
        issues,
        path,
        row,
        branch,
        events
      ) do
    publication_events =
      events
      |> list_maps()
      |> Enum.filter(&(Map.get(&1, "type") == "timeline_publication_pressure"))

    publication_risks =
      branch
      |> map_field("risk_indicators")
      |> list_maps()
      |> Enum.filter(&(Map.get(&1, "type") == "timeline_publication_pressure"))

    Enum.reduce(
      @branch_comparison_timeline_publication_fields,
      issues,
      fn {row_field, event_field, risk_field}, acc ->
        event_values = branch_event_unique_values(publication_events, [event_field])

        risk_values =
          if is_binary(risk_field) do
            branch_event_unique_values(publication_risks, [risk_field])
          else
            []
          end

        expected = if risk_values == [], do: event_values, else: risk_values

        validate_optional_copy(
          acc,
          path <> ".#{row_field}",
          row,
          row_field,
          expected,
          "must match the enclosing branch timeline-publication #{event_field} values using nonempty risk-summary precedence"
        )
      end
    )
  end

  def validate_branch_comparison_timeline_lifecycle_state_fields(
        issues,
        path,
        row,
        branch,
        events
      ) do
    lifecycle_events =
      events
      |> list_maps()
      |> Enum.filter(&(Map.get(&1, "type") == "timeline_lifecycle_state_pressure"))

    lifecycle_risks =
      branch
      |> map_field("risk_indicators")
      |> list_maps()
      |> Enum.filter(&(Map.get(&1, "type") == "timeline_lifecycle_state_review"))

    issues =
      Enum.reduce(
        @branch_comparison_timeline_lifecycle_state_value_fields,
        issues,
        fn {row_field, event_field, risk_field}, acc ->
          event_values = branch_event_unique_values(lifecycle_events, [event_field])

          risk_values =
            if is_binary(risk_field) do
              branch_event_unique_values(lifecycle_risks, [risk_field])
            else
              []
            end

          expected = if risk_values == [], do: event_values, else: risk_values

          validate_optional_copy(
            acc,
            path <> ".#{row_field}",
            row,
            row_field,
            expected,
            "must match the enclosing branch timeline lifecycle-state #{event_field} values using nonempty risk-summary precedence"
          )
        end
      )

    Enum.reduce(
      @branch_comparison_timeline_lifecycle_state_action_fields,
      issues,
      fn {row_field, event_field, rejected_values}, acc ->
        validate_optional_copy(
          acc,
          path <> ".#{row_field}",
          row,
          row_field,
          branch_event_unique_map_keys(lifecycle_events, event_field, rejected_values),
          "must match the enclosing branch timeline lifecycle-state #{event_field} keys"
        )
      end
    )
  end

  def validate_branch_comparison_timeline_activity_lifecycle_state_fields(
        issues,
        path,
        row,
        branch,
        events
      ) do
    lifecycle_events =
      events
      |> list_maps()
      |> Enum.filter(&(Map.get(&1, "type") == "timeline_activity_lifecycle_state_pressure"))

    lifecycle_risks =
      branch
      |> map_field("risk_indicators")
      |> list_maps()
      |> Enum.filter(&(Map.get(&1, "type") == "timeline_activity_lifecycle_state_review"))

    Enum.reduce(
      @branch_comparison_timeline_activity_lifecycle_state_fields,
      issues,
      fn {row_field, event_fields, risk_fields}, acc ->
        event_values = branch_event_unique_values(lifecycle_events, event_fields)
        risk_values = branch_event_unique_values(lifecycle_risks, risk_fields)
        expected = if risk_values == [], do: event_values, else: risk_values

        validate_optional_copy(
          acc,
          path <> ".#{row_field}",
          row,
          row_field,
          expected,
          "must match the enclosing branch timeline activity lifecycle-state values using nonempty risk-summary precedence"
        )
      end
    )
  end

  def validate_branch_comparison_timeline_activity_precondition_fields(
        issues,
        path,
        row,
        events
      ) do
    validate_branch_comparison_filtered_event_fields(
      issues,
      path,
      row,
      events,
      "timeline_activity_precondition_pressure",
      @branch_comparison_timeline_activity_precondition_fields,
      "timeline activity-precondition"
    )
  end

  def validate_branch_comparison_timeline_preservation_fields(issues, path, row, events) do
    validate_branch_comparison_filtered_event_fields(
      issues,
      path,
      row,
      events,
      "timeline_preservation_pressure",
      @branch_comparison_timeline_preservation_fields,
      "timeline-preservation"
    )
  end

  defp validate_branch_comparison_filtered_event_fields(
         issues,
         path,
         row,
         events,
         event_type,
         fields,
         context
       ) do
    filtered_events =
      events
      |> list_maps()
      |> Enum.filter(&(Map.get(&1, "type") == event_type))

    Enum.reduce(fields, issues, fn {row_field, event_field}, acc ->
      validate_optional_copy(
        acc,
        path <> ".#{row_field}",
        row,
        row_field,
        branch_event_unique_values(filtered_events, [event_field]),
        "must match the enclosing branch #{context} #{event_field} values"
      )
    end)
  end

  defp branch_event_unique_map_keys(events, field, rejected_values) when is_list(events) do
    events
    |> Enum.flat_map(fn event ->
      case map_field(event, field) do
        %{} = map -> Map.keys(map)
        _value -> []
      end
    end)
    |> Enum.map(fn
      value when is_atom(value) -> Atom.to_string(value)
      value -> value
    end)
    |> Enum.filter(&(is_binary(&1) and &1 != "" and &1 not in rejected_values))
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp branch_event_unique_map_keys(_events, _field, _rejected_values), do: []
end
