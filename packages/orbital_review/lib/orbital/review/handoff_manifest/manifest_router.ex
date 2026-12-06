defmodule Orbital.Review.HandoffManifest.ManifestRouter do
  @moduledoc false
  # Routes an artifact to the `HandoffManifest.from_*` builder for its contract.
  #
  # `@rules` is an ordered table of `{pattern, builder, guard}`. A pattern is a
  # string-keyed map whose values are literals, nested patterns, or `:map`
  # (any map). A `false` guard matches regardless of other keys, `true`
  # additionally requires the artifact to carry no `"schema_contract"`, and
  # `{:unwrap, key}` dispatches the nested artifact under `key`. Atom-keyed
  # input is stringified once and matched against the same table.

  alias Orbital.Review.{
    Families.Support.JsonNormalization,
    HandoffManifest.ManifestContractDiagnostics
  }

  @manifest_contract "scheduler_handoff_manifest.v2"

  @rules [
    {%{"campaign_plan" => :map}, :from_campaign_artifact, {:unwrap, "campaign_plan"}},
    {%{"candidate_refresh" => :map}, :from_candidate_refresh_artifact,
     {:unwrap, "candidate_refresh"}},
    {%{"schema_contract" => "timeline_diff_summary.v1"}, :from_timeline_diff_summary, false},
    {%{"model" => "artifact_only_timeline_diff_summary"}, :from_timeline_diff_summary, true},
    {%{"model" => "artifact_only_timeline_dependency_impact_summary"},
     :from_timeline_dependency_impact_summary, true},
    {%{"model" => "artifact_only_timeline_publication_summary"},
     :from_timeline_publication_summary, true},
    {%{"model" => "artifact_only_timeline_activity_precondition_summary"},
     :from_timeline_activity_precondition_summary, true},
    {%{"model" => "artifact_only_timeline_lifecycle_state_summary"},
     :from_timeline_lifecycle_state_summary, true},
    {%{"model" => "artifact_only_timeline_activity_state"}, :from_timeline_activity_state, true},
    {%{"model" => "artifact_only_timeline_activity_status_state"},
     :from_timeline_activity_status_state, true},
    {%{"model" => "artifact_only_timeline_activity_approval_state"},
     :from_timeline_activity_approval_state, true},
    {%{"model" => "artifact_only_timeline_activity_lifecycle_state"},
     :from_timeline_activity_lifecycle_state, true},
    {%{"model" => "artifact_only_lifecycle_preservation_summary"},
     :from_timeline_preservation_report, true},
    {%{"model" => "artifact_only_lifecycle_preservation_status"},
     :from_timeline_preservation_status, true},
    {%{"schema_contract" => "timeline_integrity_report.v2"}, :from_timeline_integrity_report,
     false},
    {%{"model" => "artifact_only_timeline_integrity_summary"}, :from_timeline_integrity_report,
     true},
    {%{"schema_contract" => "timeline_transition_application_summary.v2"},
     :from_timeline_transition_application_summary, false},
    {%{"model" => "artifact_only_timeline_transition_application_summary"},
     :from_timeline_transition_application_summary, true},
    {%{"schema_version" => 3}, :from_repair_artifact, true},
    {%{"schema_version" => 2, "run" => :map, "execution_report" => :map}, :from_result_artifact,
     true},
    {%{"schema_version" => 4}, :from_strategy_artifact, true},
    {%{"schema_version" => 2}, :from_campaign_artifact, true},
    {%{"schema_contract" => "campaign_repair.v3"}, :from_repair_artifact, false},
    {%{"schema_contract" => "campaign_strategy.v4"}, :from_strategy_artifact, false},
    {%{"schema_contract" => "campaign_plan.v2"}, :from_campaign_artifact, false},
    {%{"schema_contract" => "candidate_refresh.v2"}, :from_candidate_refresh_artifact, false},
    {%{"schema_contract" => "result_artifact.v2"}, :from_result_artifact, false},
    {%{"scheduler_handoff" => %{"schema_contract" => "proposed_contact.v2"}},
     :from_proposed_contact, true},
    {%{"schema_contract" => "proposed_contact.v2"}, :from_proposed_contact, false},
    {%{"schema_contract" => "planned_activity.v2"}, :from_planned_activity, false},
    {%{"schema_contract" => "realized_activity.v1"}, :from_realized_activity, false},
    {%{"schema_contract" => "realized_state_snapshot.v2"}, :from_realized_state_snapshot, false},
    {%{"schema_contract" => "operator_review_package.v2"}, :from_operator_review_package, false},
    {%{"schema_contract" => "timeline_feedback_report.v2"}, :from_timeline_feedback_report,
     false},
    {%{"schema_contract" => "operational_timeline_report.v2"}, :from_operational_timeline_report,
     false},
    {%{"schema_contract" => "contact_contention_report.v2"}, :from_contact_contention_report,
     false},
    {%{"schema_contract" => "contact_contention_resolution_report.v2"},
     :from_contact_contention_resolution_report, false},
    {%{"schema_contract" => "command_window_report.v2"}, :from_command_window_report, false},
    {%{"schema_contract" => "station_calendar_report.v2"}, :from_station_calendar_report, false},
    {%{"schema_contract" => "station_reservation_report.v2"}, :from_station_reservation_report,
     false},
    {%{"schema_contract" => "link_capacity_report.v2"}, :from_link_capacity_report, false},
    {%{"schema_contract" => "contact_allocation_report.v2"}, :from_contact_allocation_report,
     false},
    {%{"schema_contract" => "contact_allocation_capacity_pack_summary.v2"},
     :from_contact_allocation_capacity_pack_summary, false},
    {%{"schema_contract" => "contact_allocation_reservation_conflict_summary.v2"},
     :from_contact_allocation_reservation_conflict_summary, false},
    {%{"schema_contract" => "contact_intent.v2"}, :from_contact_intent, false},
    {%{"schema_contract" => "resource_projection_report.v2"}, :from_resource_projection_report,
     false},
    {%{"schema_contract" => "resource_projection_flow_summary.v2"},
     :from_resource_projection_flow_summary, false},
    {%{"schema_contract" => "contact_filter_report.v2"}, :from_contact_filter_report, false},
    {%{"schema_contract" => "candidate_diff_report.v1"}, :from_candidate_diff_report, false},
    {%{"schema_contract" => "candidate_rejection_report.v2"}, :from_candidate_rejection_report,
     false},
    {%{"schema_contract" => "provider_counteroffer_report.v2"},
     :from_provider_counteroffer_report, false},
    {%{"schema_contract" => "invalidated_candidate.v1"}, :from_invalidated_candidate, false},
    {%{"schema_contract" => "resource_filter_report.v2"}, :from_resource_filter_report, false},
    {%{"schema_contract" => "freshness_report.v1"}, :from_freshness_report, false},
    {%{"schema_contract" => "refresh_budget_report.v1"}, :from_refresh_budget_report, false},
    {%{"schema_contract" => "constraint_report.v1"}, :from_constraint_report, false},
    {%{"schema_contract" => "objective_satisfaction_report.v1"},
     :from_objective_satisfaction_report, false},
    {%{"schema_contract" => "maneuver_recommendation.v1"}, :from_maneuver_recommendation, false},
    {%{"schema_contract" => "maneuver_execution_delta.v1"}, :from_maneuver_execution_delta,
     false},
    {%{"schema_contract" => "maneuver_review_report.v2"}, :from_maneuver_review_report, false},
    {%{"schema_contract" => "timeline_diff_report.v2"}, :from_timeline_diff_report, false},
    {%{"schema_contract" => "timeline_dependency_impact_summary.v2"},
     :from_timeline_dependency_impact_summary, false},
    {%{"schema_contract" => "timeline_publication_summary.v2"},
     :from_timeline_publication_summary, false},
    {%{"schema_contract" => "timeline_activity_precondition_summary.v1"},
     :from_timeline_activity_precondition_summary, false},
    {%{"schema_contract" => "timeline_lifecycle_state_summary.v1"},
     :from_timeline_lifecycle_state_summary, false},
    {%{"schema_contract" => "timeline_activity_state.v2"}, :from_timeline_activity_state, false},
    {%{"schema_contract" => "timeline_activity_status_state.v1"},
     :from_timeline_activity_status_state, false},
    {%{"schema_contract" => "timeline_activity_approval_state.v1"},
     :from_timeline_activity_approval_state, false},
    {%{"schema_contract" => "timeline_activity_lifecycle_state.v2"},
     :from_timeline_activity_lifecycle_state, false},
    {%{"schema_contract" => "timeline_preservation_report.v1"},
     :from_timeline_preservation_report, false},
    {%{"schema_contract" => "timeline_preservation_status.v1"},
     :from_timeline_preservation_status, false},
    {%{"model" => "artifact_only_timeline_diff_summary"}, :from_timeline_diff_summary, true},
    {%{"model" => "artifact_only_timeline_integrity_summary"}, :from_timeline_integrity_report,
     true},
    {%{"model" => "artifact_only_timeline_transition_application_summary"},
     :from_timeline_transition_application_summary, true},
    {%{"schema_contract" => "timeline_transition_application_report.v2"},
     :from_timeline_transition_application_report, false},
    {%{"schema_contract" => "approval_requirement.v2"}, :from_approval_requirement, false},
    {%{"schema_contract" => "policy_decision.v2"}, :from_policy_decision, false},
    {%{"schema_contract" => "branch_comparison_report.v1"}, :from_branch_comparison_report,
     false},
    {%{"schema_contract" => "ranking_comparison_report.v1"}, :from_ranking_comparison_report,
     false},
    {%{"schema_contract" => "score_term_report.v1"}, :from_score_term_report, false},
    {%{"schema_contract" => "objective_tradeoff_report.v1"}, :from_objective_tradeoff_report,
     false},
    {%{"schema_contract" => "pareto_frontier_report.v1"}, :from_pareto_frontier_report, false},
    {%{"schema_contract" => "schema_validation_report.v1"}, :from_schema_validation_report,
     false},
    {%{"schema_contract" => "schema_validation_batch_report.v1"},
     :from_schema_validation_batch_report, false},
    {%{"schema_contract" => "execution_report.v1"}, :from_execution_report, false},
    {%{"schema_contract" => "operational_readiness_report.v2"},
     :from_operational_readiness_report, false},
    {%{"schema_contract" => "quality_gate_report.v2"}, :from_quality_gate_report, false}
  ]

  def route(%{} = artifact, opts) do
    cond do
      manifest?(artifact) -> artifact
      builder = find(artifact) -> dispatch(builder, artifact, opts)
      true -> route_stringified(artifact, opts)
    end
  end

  def route(_artifact, _opts) do
    raise ArgumentError, "scheduler handoff artifact must be a map"
  end

  defp route_stringified(artifact, opts) do
    normalized = JsonNormalization.stringify_keys(artifact)

    cond do
      manifest?(normalized) -> normalized
      builder = find(normalized) -> dispatch(builder, normalized, opts)
      true -> unsupported!(artifact)
    end
  end

  defp manifest?(artifact), do: artifact["schema_contract"] == @manifest_contract

  defp find(artifact) do
    Enum.find_value(@rules, fn {pattern, builder, guard} ->
      if matches?(artifact, pattern) and guard_ok?(artifact, guard), do: {builder, guard}
    end)
  end

  defp dispatch({builder, guard}, artifact, opts) do
    artifact =
      case guard do
        {:unwrap, key} -> Map.fetch!(artifact, key)
        _guard -> artifact
      end

    apply(Orbital.Review.HandoffManifest, builder, [artifact, opts])
  end

  defp guard_ok?(_artifact, false), do: true
  defp guard_ok?(artifact, true), do: not is_map_key(artifact, "schema_contract")
  defp guard_ok?(_artifact, {:unwrap, _key}), do: true

  defp matches?(value, :map), do: is_map(value)

  defp matches?(value, %{} = pattern) when is_map(value) do
    Enum.all?(pattern, fn {key, expected} ->
      case value do
        %{^key => actual} -> matches?(actual, expected)
        _value -> false
      end
    end)
  end

  defp matches?(value, expected), do: value == expected

  defp unsupported!(artifact) do
    contract = ManifestContractDiagnostics.unsupported_contract(artifact)

    raise ArgumentError,
          "unsupported scheduler handoff artifact contract #{inspect(contract)}; " <>
            "supported contracts: " <>
            (Orbital.Review.HandoffManifest.capability()
             |> ManifestContractDiagnostics.supported_contracts())
  end
end
