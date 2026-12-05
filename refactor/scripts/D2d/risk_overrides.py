"""D2d: the computed fields of the risk declarations that are not plain copies (see gen_risk.py)."""
PRIO = "RiskSeverity.priority()"


def prio(var):
    return "{:priority, {:bound, :%s}, %s}" % (var, PRIO)


def keys(f):
    return '{:keys, "%s"}' % f


HIGH = '{:const, "high"}, {:const, "medium"}}'
SEV = '{:if_any_in, [%s], RiskSeverity.%s(), ' + HIGH

READINESS = dict(
    bind="[levels: %s, imports: %s, statuses: %s, level: %s, import: %s, status: %s]"
    % (keys("readiness_level_counts"), keys("import_classification_counts"), keys("status_counts"), prio("levels"), prio("imports"), prio("statuses")),
    fields={
        "severity": SEV % ("{:bound, :level}, {:bound, :import}, {:bound, :status}", "blocked"),
        "readiness_level": "{:bound, :level}",
        "import_classification": "{:bound, :import}",
        "operational_readiness_status": "{:bound, :status}",
    },
)
QUALITY = dict(
    bind="[levels: %s, imports: %s, gate_statuses: %s, gate_classes: %s, level: %s, import: %s, gate_status: %s, gate_class: %s]"
    % (keys("readiness_level_counts"), keys("import_classification_counts"), keys("gate_status_counts"), keys("gate_classification_counts"), prio("levels"), prio("imports"), prio("gate_statuses"), prio("gate_classes")),
    fields={
        "severity": SEV % ("{:bound, :level}, {:bound, :import}, {:bound, :gate_status}, {:bound, :gate_class}", "blocked"),
        "readiness_level": "{:bound, :level}",
        "import_classification": "{:bound, :import}",
        "quality_gate_status": "{:bound, :gate_status}",
        "gate_classification": "{:bound, :gate_class}",
    },
)

OVERRIDES = {
    "operational_readiness": READINESS,
    "quality_gate": QUALITY,
    "contact_filter": dict(fields={"directions": '{:union, [%s, {:copy, "directions"}]}' % keys("direction_counts")}),
    "station_calendar": dict(
        fields={
            "ground_station_ids": "{:union, [%s, %s]}" % (keys("affected_contact_ground_station_counts"), keys("provider_calendar_contention_ground_station_counts")),
            "directions": "{:union, [%s, %s]}" % (keys("direction_counts"), keys("provider_calendar_contention_direction_counts")),
        }
    ),
    "provider_counteroffer": dict(
        fields={
            "counteroffer_ids": '{:union, [{:copy, "review_counteroffer_ids"}, {:copy, "impact_counteroffer_ids"}, {:copy, "timing_shift_counteroffer_ids"}, {:copy, "cost_delta_counteroffer_ids"}, {:values, "counteroffer_ids_by_import_status"}, {:values, "counteroffer_ids_by_required_import_action"}, {:values, "counteroffer_ids_by_lock_deadline_status"}]}'
        }
    ),
    "timeline_publication": dict(
        keys_extra={"downstream_invalidation_reasons": "downstream_invalidation_reason_counts", "changed_fields": "changed_field_counts"},
        fields={"changed_timeline_ids": "{:fun, &changed_timeline_ids/1}"},
        hooks="""
  # The report's changed timelines, else those it lists under each changed field.
  defp changed_timeline_ids(summary) do
    case Map.get(summary, "changed_timeline_ids") do
      [_ | _] = ids ->
        ids

      _other ->
        summary
        |> Map.get("timeline_ids_by_changed_field", %{})
        |> Map.values()
        |> List.flatten()
        |> Enum.uniq()
        |> Enum.sort()
    end
  end
""",
    ),
    "timeline_transition_application": dict(fields={"required_operator_actions": '{:keys_except, "required_operator_action_counts", ["none"]}'}),
    "timeline_activity_state": dict(
        fields={
            "action_routing_activity_ids": '{:union, [{:nested_values, "action_routing", "activity_ids"}]}',
            "action_routing_timeline_ids": '{:union, [{:nested_values, "action_routing", "timeline_ids"}]}',
            "status_transition_categories": '{:union, [{:nested_values, "action_routing", "status_transition_categories"}]}',
            "approval_transition_categories": '{:union, [{:nested_values, "action_routing", "approval_transition_categories"}]}',
        }
    ),
    "schema_validation": dict(
        bind='[statuses: {:union, [%s, {:tokens, [{"error_count", "fail"}, {"warning_count", "warning"}, {"remediation_count", "warning"}]}]}, modes: %s, contracts: %s, actions: %s, categories: %s, issue_severity: {:cond, [{[{:positive, "error_count"}], {:const, "error"}}, {[{:positive, "warning_count"}], {:const, "warning"}}], {:const, nil}}]'
        % (keys("status_counts"), keys("validation_mode_counts"), keys("validated_contract_counts"), keys("remediation_action_counts"), keys("remediation_category_counts")),
        fields={
            "severity": SEV % (prio("statuses") + ", {:bound, :issue_severity}", "validation_high"),
            "validation_status": prio("statuses"),
            "validation_statuses": "{:bound, :statuses}",
            "validation_mode": prio("modes"),
            "validated_contract": prio("contracts"),
            "issue_severity": "{:bound, :issue_severity}",
            "remediation_action": prio("actions"),
            "remediation_category": prio("categories"),
        },
    ),
    "freshness": dict(
        bind='[statuses: {:fun, &statuses/1}, status: {:priority, {:bound, :statuses}, ["stale", "unknown", "current"] ++ RiskSeverity.priority()}]',
        fields={
            "severity": SEV % ("{:bound, :status}", "validation_high"),
            "freshness_status": "{:bound, :status}",
            "freshness_statuses": "{:bound, :statuses}",
            "state_quality_status": "{:bound, :status}",
            "stale_reasons": "{:union, [{:copy, \"stale_reasons\"}, %s]}" % keys("stale_reason_counts"),
            "unknown_reasons": "{:union, [{:copy, \"unknown_reasons\"}, %s]}" % keys("unknown_reason_counts"),
        },
        hooks="""
  # The statuses the report lists, the positive reason counts imply and the stale and unknown
  # reasons (or their counts) imply.
  defp statuses(summary) do
    counts =
      for {field, status} <- [{"stale_reason_count", "stale"}, {"unknown_reason_count", "unknown"}],
          Flags.holds?([{:positive, field}], summary),
          do: status

    reasons =
      for {values, status} <- [
            {Map.get(summary, "stale_reasons"), "stale"},
            {Risk.keys(summary, "stale_reason_counts"), "stale"},
            {Map.get(summary, "unknown_reasons"), "unknown"},
            {Risk.keys(summary, "unknown_reason_counts"), "unknown"}
          ],
          values not in [nil, []],
          do: status

    Risk.sorted([Risk.keys(summary, "status_counts"), counts, reasons])
  end
""",
    ),
    "refresh_budget": dict(
        bind="[status: {:fun, &limit_status/1}]",
        fields={
            "severity": SEV % ("{:bound, :status}", "validation_high"),
            "candidate_limit_status": "{:bound, :status}",
            "refresh_budget_status": "{:bound, :status}",
            "kept_candidate_ids": '{:union, [{:copy, "kept_candidate_ids"}]}',
            "dropped_candidate_ids": '{:union, [{:copy, "dropped_candidate_ids"}]}',
        },
        hooks="""
  defp limit_status(summary) do
    cond do
      Flags.holds?([{:positive, "invalid_candidate_limit_policy_count"}], summary) or
          Risk.keys(summary, "invalid_candidate_limit_policy_reason_counts") != [] ->
        "invalid"

      Flags.holds?([{:positive, "dropped_candidate_count"}], summary) or
          Risk.sorted(Map.get(summary, "dropped_candidate_ids")) != [] ->
        "dropped"

      Map.get(summary, "branch_local_candidate_limit_applied") == true ->
        "limited"

      true ->
        nil
    end
  end
""",
    ),
    "validation_safety_case": dict(
        bind="[statuses: %s, evidence: %s, contracts: %s, headline: {:fun, &headline_statuses/1}, action: {:fun, &action/1}]"
        % (keys("status_counts"), keys("evidence_status_counts"), keys("input_contract_counts")),
        fields={
            "severity": SEV % (prio("headline") + ", " + prio("evidence") + ", {:bound, :action}", "validation_high"),
            "validation_safety_case_status": prio("headline"),
            "validation_safety_case_statuses": "{:bound, :headline}",
            "evidence_status": prio("evidence"),
            "input_contract": prio("contracts"),
            "evidence_refs": '{:union, [{:values, "evidence_refs_by_status"}, {:values, "evidence_refs_by_contract"}]}',
        },
        hooks="""
  # The report's statuses when it is blocked or needs review, else the evidence statuses (if any).
  defp headline_statuses(summary) do
    statuses = Risk.keys(summary, "status_counts")
    evidence = Risk.keys(summary, "evidence_status_counts")

    cond do
      Enum.any?(statuses, &(&1 in ["blocked", "review_required"])) -> statuses
      evidence == [] -> statuses
      true -> evidence
    end
  end

  defp action(summary) do
    if "blocked" in Risk.keys(summary, "status_counts") or
         "blocked" in Risk.keys(summary, "evidence_status_counts") or
         Flags.holds?([{:positive, "blocked_evidence_count"}], summary),
       do: "review_blocked_validation_safety_case",
       else: "review_validation_safety_case"
  end
""",
    ),
    "model_acceptance": dict(
        bind='[statuses: {:union, [%s, %s, {:tokens, [{"blocked_count", "blocked"}, {"review_required_count", "review_required"}, {"accepted_count", "accepted"}]}]}, levels: %s]'
        % (keys("status_counts"), keys("model_ids_by_status"), keys("validation_level_counts")),
        fields={
            "severity": SEV % (prio("statuses"), "validation_high"),
            "model_ids": '{:union, [{:values, "model_ids_by_status"}, {:values, "model_ids_by_validation_level"}, {:values, "model_ids_by_intended_use"}]}',
            "model_acceptance_statuses": "{:bound, :statuses}",
            "model_acceptance_status": prio("statuses"),
            "model_status": prio("statuses"),
            "validation_level": prio("levels"),
        },
    ),
}
