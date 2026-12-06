defmodule Orbital.Governance.Policy do
  @moduledoc """
  Shared policy classification for planning artifacts.

  The module returns artifact rows only. It does not approve, schedule, or
  execute operational work; it classifies planner recommendations so the scheduler and
  operators can see which rule or fallback boundary was applied.
  """

  alias Orbital.Artifact.Encoding

  alias Orbital.Governance.Policy.{
    ApprovalPolicyNormalizer,
    DecisionBuilder,
    RequirementContext,
    RuleMatchBuilder
  }

  @classifications ["auto_approvable", "operator_review_required", "blocked_by_policy"]
  @default_blocked_risk_types ["spacecraft_degraded_unprotected", "no_viable_downlink"]
  @escalation_fields [
    "escalation_level",
    "escalation_queue",
    "escalation_role",
    "required_authority",
    "sla_s"
  ]
  # Built-in bundles are data in priv/policy_bundles/*.exs, read at compile time.
  @bundle_dir Application.app_dir(:orbital_governance, "priv/policy_bundles")
  @bundle_files @bundle_dir |> Path.join("*.exs") |> Path.wildcard() |> Enum.sort()
  for file <- @bundle_files, do: @external_resource(file)

  @policy_bundles Map.new(@bundle_files, fn file ->
                    {bundle, _binding} = Code.eval_file(file)
                    {bundle["id"], bundle}
                  end)

  @doc """
  Declares the policy artifact model, match dimensions, and known limits.
  """
  def capabilities do
    %{
      artifact_contract: "policy_decision.v2",
      model: :artifact_only_approval_policy_classification,
      validation_level: :artifact_contract,
      classifications: @classifications,
      scheduler_handoff_statuses: scheduler_handoff_statuses(),
      direction_aliases: RequirementContext.direction_aliases(),
      match_dimensions: [
        :action,
        :actions,
        :activity_type,
        :activity_types,
        :requirement_type,
        :requirement_types,
        :risk_type,
        :risk_types,
        :spacecraft_id,
        :spacecraft_ids,
        :target_id,
        :target_ids,
        :event_type,
        :event_types,
        :feasibility_status,
        :direction,
        :directions,
        :ground_station_id,
        :ground_station_ids,
        :station_id,
        :station_ids,
        :station_availability,
        :station_availabilities,
        :station_contention_status,
        :station_contention_statuses,
        :station_reservation_id,
        :station_reservation_ids,
        :station_reserved_by,
        :station_reserved_bys,
        :station_reservation_status,
        :station_reservation_statuses,
        :station_reservation_match_status,
        :station_reservation_match_statuses,
        :station_calendar_entry_id,
        :station_calendar_entry_ids,
        :station_calendar_reserved_by,
        :station_calendar_reserved_bys,
        :station_calendar_reservation_status,
        :station_calendar_reservation_statuses,
        :station_calendar_status,
        :station_calendar_statuses,
        :station_calendar_entry_ambiguous,
        :station_calendar_ambiguous_entry_id,
        :station_calendar_ambiguous_entry_ids,
        :station_calendar_ambiguous_entry_count_min,
        :station_calendar_ambiguous_entry_count_max,
        :contention_window_s_min,
        :total_contact_duration_s_min,
        :overlap_duration_s_min,
        :max_concurrent_contacts_min,
        :overlap_contact_pair_count_min,
        :station_calendar_trust_boundary_status,
        :station_calendar_trust_boundary_statuses,
        :station_calendar_direction,
        :station_calendar_directions,
        :resource_scope,
        :resource_scopes,
        :selection_reason,
        :selection_reasons,
        :selected_priority_source,
        :selected_priority_sources,
        :contact_result,
        :contact_results,
        :command_result,
        :command_results,
        :observation_result,
        :observation_results,
        :maneuver_result,
        :maneuver_results,
        :priority_field_without_numeric_evidence,
        :priority_fields_without_numeric_evidence_count_min,
        :priority_fields_without_numeric_evidence,
        :resolution_status,
        :resolution_statuses,
        :resolution_issue,
        :resolution_issues,
        :station_calendar_provider_id,
        :station_calendar_provider_ids,
        :station_calendar_provider_entry_id,
        :station_calendar_provider_entry_ids,
        :station_calendar_reservation_id,
        :station_calendar_reservation_ids,
        :required_operator_action,
        :required_operator_actions,
        :operator_action_reason,
        :operator_action_reasons,
        :allocation_status,
        :allocation_statuses,
        :effective_allocation_status,
        :effective_allocation_statuses,
        :allocation_reason,
        :allocation_reasons,
        :suppressed_reason,
        :suppressed_reasons,
        :resource_blocking_dimension,
        :resource_blocking_dimensions,
        :transition_decision,
        :transition_decisions,
        :application_status,
        :application_statuses,
        :planned_protection_decision,
        :planned_protection_decisions,
        :planned_protection_category,
        :planned_protection_categories,
        :timeline_integrity_status,
        :timeline_integrity_statuses,
        :timeline_integrity_issue_type,
        :timeline_integrity_issue_types,
        :source_timeline_integrity_status,
        :source_timeline_integrity_statuses,
        :source_timeline_integrity_issue_type,
        :source_timeline_integrity_issue_types,
        :replacement_timeline_integrity_status,
        :replacement_timeline_integrity_statuses,
        :replacement_timeline_integrity_issue_type,
        :replacement_timeline_integrity_issue_types,
        :source_protection_decision,
        :source_protection_decisions,
        :source_protection_category,
        :source_protection_categories,
        :replacement_protection_decision,
        :replacement_protection_decisions,
        :replacement_protection_category,
        :replacement_protection_categories,
        :review_queue,
        :review_queues,
        :review_queue_key,
        :review_queue_keys,
        :scheduler_handoff_status,
        :scheduler_handoff_statuses,
        :capacity_fraction_min,
        :capacity_fraction_max,
        :actual_completion_fraction_min,
        :actual_completion_fraction_max,
        :contact_success,
        :contact_success_factor_min,
        :contact_success_factor_max,
        :command_success,
        :command_success_factor_min,
        :command_success_factor_max,
        :observation_success_factor_min,
        :observation_success_factor_max,
        :maneuver_success_factor_min,
        :maneuver_success_factor_max,
        :status,
        :statuses,
        :approval_status,
        :approval_statuses,
        :policy_classification,
        :policy_classifications,
        :resource_pressure_status,
        :resource_pressure_statuses,
        :resource_pressure_type,
        :resource_pressure_types,
        :resource_source_quality,
        :resource_source_qualities,
        :resource_trust_boundary,
        :resource_trust_boundaries,
        :resource_trust_boundary_status,
        :resource_trust_boundary_statuses,
        :first_resource_pressure_kind,
        :first_resource_pressure_kinds,
        :feedback_source,
        :feedback_sources,
        :feedback_scope,
        :feedback_scopes,
        :trust_boundary,
        :trust_boundaries,
        :source_event_type,
        :source_event_types,
        :locked,
        :degraded,
        :payload_available,
        :antenna_available
      ],
      fallback_policy_fields: [
        :auto_approvable_risk_limit,
        :auto_approvable_approval_count_limit,
        :operator_review_risk_limit,
        :blocked_risk_types
      ],
      escalation_fields: Enum.map(@escalation_fields, &String.to_atom/1),
      adapter_hooks: [
        :organization_policy_bundle,
        :inline_policy_bundle
      ],
      policy_bundles: Map.keys(@policy_bundles) |> Enum.sort(),
      provider_result_map_value_keys: RequirementContext.provider_result_map_value_keys(),
      known_limits: [
        :artifact_classification_only,
        :no_command_execution,
        :no_schedule_mutation,
        :no_external_authority_lookup,
        :no_multi_step_workflow_execution
      ]
    }
  end

  @doc """
  Returns built-in reusable approval policy bundles.
  """
  def bundles, do: @policy_bundles |> Map.values() |> Enum.sort_by(& &1["id"])

  @doc """
  Returns a built-in approval policy bundle by ID.
  """
  def bundle!(id) do
    id = to_string(id)

    case Map.fetch(@policy_bundles, id) do
      {:ok, bundle} -> bundle
      :error -> raise ArgumentError, "unknown policy bundle #{inspect(id)}"
    end
  end

  @doc """
  Returns a checked-in-artifact shaped built-in approval policy bundle by ID.

  The artifact wrapper preserves the runtime bundle exactly, then adds explicit
  provenance and artifact-only assumptions for import-gate fixtures.
  """
  def bundle_artifact!(id) do
    id = to_string(id)

    id
    |> bundle!()
    |> Map.put("provenance", %{
      "source" => "policy.bundle",
      "bundle_id" => id
    })
    |> Map.put("model_limits", model_limits())
    |> Map.put("assumptions", %{
      "boundary" => "artifact_only_no_authority_lookup",
      "workflow_execution" => "none"
    })
  end

  @doc """
  Returns checked-in-artifact shaped built-in approval policy bundles.
  """
  def bundle_artifacts,
    do: @policy_bundles |> Map.keys() |> Enum.sort() |> Enum.map(&bundle_artifact!/1)

  @doc """
  Builds a schema-valid organization-specific policy bundle.

  The returned bundle is still artifact-only: it can classify work and carry
  adapter provenance, but it does not call an external authority system or
  execute a workflow.
  """
  def organization_policy_bundle(id, approval_policy, opts \\ []) do
    opts = opts |> Enum.into(%{}) |> Encoding.stringify_keys()
    provenance = Map.get(opts, "provenance", %{})

    %{
      "schema_contract" => "policy_bundle.v2",
      "id" => to_string(id),
      "description" =>
        Map.get(
          opts,
          "description",
          "Organization-specific artifact-only approval policy bundle."
        ),
      "approval_policy" =>
        approval_policy
        |> normalize_approval_policy()
        |> Map.drop(["policy_bundle_id", "policy_bundle_provenance"]),
      "model_limits" => model_limits(),
      "provenance" =>
        %{
          "source" => "organization_policy_adapter",
          "adapter" => Map.get(opts, "adapter"),
          "organization_id" => Map.get(opts, "organization_id"),
          "policy_source" => Map.get(opts, "policy_source"),
          "trust_boundary" => Map.get(opts, "trust_boundary", "organization_policy_adapter")
        }
        |> Map.merge(provenance)
        |> Encoding.compact_map()
    }
    |> Encoding.maybe_put("assumptions", Map.get(opts, "assumptions"))
  end

  @doc """
  Normalizes approval policy maps into deterministic string-keyed maps.
  """
  def normalize_approval_policy(policy) do
    ApprovalPolicyNormalizer.normalize(policy, &bundle!/1, @default_blocked_risk_types)
  end

  @doc """
  Classifies a branch approval boundary.
  """
  def decide(approval_requirements, risk_indicators, branch, candidate_plan, policy) do
    policy = normalize_approval_policy(policy)

    raw_rule_matches =
      policy["action_rules"]
      |> Enum.flat_map(fn rule ->
        approval_rule_matches(
          rule,
          approval_requirements,
          risk_indicators,
          branch,
          candidate_plan
        )
      end)

    DecisionBuilder.build(
      raw_rule_matches,
      approval_requirements,
      risk_indicators,
      policy,
      model_limits(),
      @escalation_fields
    )
  end

  @doc """
  Classifies a branch with an optional caller-supplied authority context.

  `:authority_context_mode` must be `:explicit` or `"explicit"` to activate
  fail-closed authority evaluation. The legacy `/5` function remains the exact
  default and does not inspect application or process configuration.
  """
  def decide(approval_requirements, risk_indicators, branch, candidate_plan, policy, opts)
      when is_list(opts) or is_map(opts) do
    result = decide(approval_requirements, risk_indicators, branch, candidate_plan, policy)
    authority_evaluation = Orbital.Governance.AuthorityContext.evaluate_options(opts)

    apply_authority_context(result, authority_evaluation)
  end

  @doc """
  scheduler handoff status vocabulary shared by policy rule matches and the timeline.
  """
  def scheduler_handoff_statuses, do: Orbital.Activity.Timeline.SchedulerHandoffPolicy.statuses()

  @doc "Known model limits as strings."
  def model_limits do
    __MODULE__.capabilities()
    |> Map.fetch!(:known_limits)
    |> Enum.map(&to_string/1)
  end

  defp approval_rule_matches(rule, approval_requirements, risk_indicators, branch, candidate_plan) do
    RuleMatchBuilder.build(
      rule,
      approval_requirements,
      risk_indicators,
      branch,
      candidate_plan,
      @escalation_fields
    )
  end

  defp apply_authority_context(result, authority_evaluation) do
    case authority_evaluation do
      :legacy ->
        result

      {:ok, authority_context, evaluation} ->
        {status, requirements, matches, decision} = result
        eligibility_status = substantive_eligibility(status)

        {status, requirements, matches,
         decision
         |> Map.put("eligibility_status", eligibility_status)
         |> Map.put("authority_context", authority_context)
         |> Map.put("authority_context_evaluation", evaluation)}

      {:error, evaluation} ->
        {_status, requirements, matches, decision} = result

        {"blocked_by_policy", requirements, matches,
         decision
         |> Map.put("classification", "blocked_by_policy")
         |> Map.put("eligibility_status", "non_eligible")
         |> Map.put("authority_context_evaluation", evaluation)}
    end
  end

  defp substantive_eligibility("blocked_by_policy"), do: "non_eligible"
  defp substantive_eligibility(_classification), do: "eligible"
end
