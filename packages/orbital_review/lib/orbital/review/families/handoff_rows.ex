defmodule Orbital.Review.Families.HandoffRows do
  @moduledoc """
  The handoff-rows stage's registry: the scheduler handoff manifest row of a review row.

  Specs live in `Families.<Family>.HandoffRows.spec/0` (`spec/1` for `{module, argument}` entries);
  the engine is `Orbital.Lineage.Rows`. A spec may carry `bind: fun` (`row -> map`), the values
  computed once per row and read through `{:bound, name}`. `@review_types` says which family
  builds the row of a review type; review types it does not list use `:generic`.
  """

  alias Orbital.Lineage.Rows

  alias Orbital.Contacts.ProviderResult

  alias Orbital.Review.HandoffManifest.{CandidateDiffFields, GenericReviewActionPolicy, ImportReadinessPolicy, ManifestMapNormalization, OperationalReadinessContext, ReviewRowMetadata}

  @families %{
    approval_requirement:
      Orbital.Review.Families.ApprovalRequirement.HandoffRows,
    candidate_diff: Orbital.Review.Families.CandidateDiff.HandoffRows,
    command_window: Orbital.Review.Families.CommandWindow.HandoffRows,
    constraint: Orbital.Review.Families.Constraint.HandoffRows,
    contact_allocation: Orbital.Review.Families.ContactAllocation.HandoffRows,
    contact_contention: Orbital.Review.Families.ContactContention.HandoffRows,
    contact_intent: Orbital.Review.Families.ContactIntent.HandoffRows,
    contact_suppression:
      {Orbital.Review.Families.Suppression.HandoffRows, "contact"},
    execution: Orbital.Review.Families.Execution.HandoffRows,
    freshness: Orbital.Review.Families.Freshness.HandoffRows,
    generic: Orbital.Review.Families.GenericReview.HandoffRows,
    link_capacity: Orbital.Review.Families.LinkCapacity.HandoffRows,
    maneuver_review: Orbital.Review.Families.ManeuverReview.HandoffRows,
    objective_satisfaction:
      Orbital.Review.Families.ObjectiveSatisfaction.HandoffRows,
    objective_tradeoff: Orbital.Review.Families.ObjectiveTradeoff.HandoffRows,
    operational_readiness:
      Orbital.Review.Families.OperationalReadiness.HandoffRows,
    operational_timeline:
      Orbital.Review.Families.OperationalTimeline.HandoffRows,
    pareto_frontier: Orbital.Review.Families.ParetoFrontier.HandoffRows,
    plan_delta: Orbital.Review.Families.PlanDelta.HandoffRows,
    policy_escalation: Orbital.Review.Families.PolicyEscalation.HandoffRows,
    proposed_contact: Orbital.Review.Families.ProposedContact.HandoffRows,
    quality_gate: Orbital.Review.Families.QualityGate.HandoffRows,
    ranking_comparison: Orbital.Review.Families.RankingComparison.HandoffRows,
    realized_feedback: Orbital.Review.Families.RealizedFeedback.HandoffRows,
    refresh_budget: Orbital.Review.Families.RefreshBudget.HandoffRows,
    resource_projection: Orbital.Review.Families.ResourceProjection.HandoffRows,
    resource_suppression:
      {Orbital.Review.Families.Suppression.HandoffRows, "resource"},
    risk_explanation: Orbital.Review.Families.RiskExplanation.HandoffRows,
    schema_validation: Orbital.Review.Families.SchemaValidation.HandoffRows,
    score_term: Orbital.Review.Families.ScoreTerm.HandoffRows,
    station_calendar: Orbital.Review.Families.StationCalendar.HandoffRows,
    station_reservation: Orbital.Review.Families.StationReservation.HandoffRows,
    strategy_recommendation:
      Orbital.Review.Families.StrategyRecommendation.HandoffRows,
    strategy_tradeoff: Orbital.Review.Families.StrategyTradeoff.HandoffRows,
    strategy_branch: Orbital.Review.Families.StrategyBranch.HandoffRows,
    timeline_diff: Orbital.Review.Families.TimelineDiff.HandoffRows,
    timeline_protection: Orbital.Review.Families.TimelineProtection.HandoffRows,
    warning: Orbital.Review.Families.Warning.HandoffRows
  }

  # review type => family
  @review_types %{
    "approval_requirement" => :approval_requirement,
    "candidate_diff_review" => :candidate_diff,
    "command_window_review" => :command_window,
    "constraint_review" => :constraint,
    "contact_allocation_review" => :contact_allocation,
    "contact_contention_recommendation" => :contact_contention,
    "contact_contention_review" => :contact_contention,
    "contact_intent_review" => :contact_intent,
    "contact_suppression" => :contact_suppression,
    "execution_review" => :execution,
    "freshness_review" => :freshness,
    "link_capacity_review" => :link_capacity,
    "maneuver_review" => :maneuver_review,
    "objective_satisfaction_review" => :objective_satisfaction,
    "objective_tradeoff_review" => :objective_tradeoff,
    "operational_readiness_review" => :operational_readiness,
    "operational_timeline_review" => :operational_timeline,
    "pareto_frontier_review" => :pareto_frontier,
    "plan_delta_review" => :plan_delta,
    "policy_escalation" => :policy_escalation,
    "quality_gate_review" => :quality_gate,
    "ranking_comparison_review" => :ranking_comparison,
    "realized_feedback" => :realized_feedback,
    "refresh_budget_review" => :refresh_budget,
    "resource_projection_review" => :resource_projection,
    "resource_suppression" => :resource_suppression,
    "risk_explanation" => :risk_explanation,
    "schema_validation_review" => :schema_validation,
    "score_term_review" => :score_term,
    "station_calendar_review" => :station_calendar,
    "station_reservation_review" => :station_reservation,
    "strategy_recommendation" => :strategy_recommendation,
    "strategy_tradeoff" => :strategy_tradeoff,
    "timeline_diff_review" => :timeline_diff,
    "timeline_protection" => :timeline_protection,
    "warning" => :warning
  }

  @doc "The family that builds the manifest row of a review type."
  @spec family(String.t() | nil) :: atom()
  def family(review_type), do: Map.get(@review_types, review_type, :generic)

  @doc "The manifest row of the review `row` at `rank` (the family follows its review type)."
  @spec row(map(), pos_integer()) :: map()
  def row(row, rank), do: build(family(row["review_type"]), row, rank)

  @doc """
  The manifest row of `family` for a review `row` at `rank`. `extra` is more `env` for the
  spec (the strategy branch row reads the recommendation it was compared with).
  """
  @spec build(atom(), map(), pos_integer(), map()) :: map()
  def build(family, row, rank, extra \\ %{}) do
    spec = spec(Map.fetch!(@families, family))
    bound = if bind = Map.get(spec, :bind), do: bind.(row), else: %{}

    Rows.build(
      Map.put(spec, :compact, &ManifestMapNormalization.compact/1),
      row,
      Map.merge(extra, %{rank: rank, functions: functions(), bound: bound})
    )
  end

  defp spec({module, argument}), do: module.spec(argument)
  defp spec(module), do: module.spec()

  @doc """
  The computed fields every manifest row starts with: id, rank, import action and status,
  the review row it reflects and its approval and scheduler handoff status. `status` is the
  default of the review row's `scheduler_handoff_status` (`nil` leaves both status fields to
  the spec), `action` the import action expression (`nil` leaves it to the spec), and
  `has_import: false` adds `has_scheduler_handoff: false`, `except: [field]` leaves fields out.
  """
  @spec header(String.t(), String.t() | nil, String.t() | nil, keyword()) :: list()
  def header(id_type, action, status, opts \\ []) do
    approval = {:default, "approval_status", "operator_review_required"}

    fixed = [
      {"rank", {:env, :rank}},
      {"import_side", {:const, "source"}},
      {"source_review_row_id", "id"},
      {"source_review_type", "review_type"},
      {"source_review_action", {:call, :source_review_action, [:row]}},
      {"source_review_row", :row},
      {"approval_status", approval}
    ]

    status_fields =
      if status do
        default = {:default, "scheduler_handoff_status", status}

        [
          {"import_status", {:call, :adapter_import_status, [default, approval]}},
          {"scheduler_handoff_status", default}
        ]
      else
        []
      end

    Enum.reject(
      if(id_type,
        do: [{"id", {:text, ["scheduler_handoff:#{id_type}:", {:first, ["id", {:env, :rank}]}]}}],
        else: []
      ) ++
        fixed ++
        if(action, do: [{"import_action", {:const, action}}], else: []) ++
        status_fields ++
        if(Keyword.get(opts, :has_import) == false,
          do: [{"has_scheduler_handoff", {:const, false}}],
          else: []
        ),
      fn {key, _expression} -> key in Keyword.get(opts, :except, []) end
    )
  end

  defp functions do
    %{
      adapter_import_status: &ImportReadinessPolicy.adapter_import_status/2,
      scheduler_handoff_present: &ImportReadinessPolicy.scheduler_handoff_present?/2,
      candidate_diff_changed_field_count: &CandidateDiffFields.count/1,
      candidate_diff_changed_fields: &CandidateDiffFields.derive/1,
      generic_review_activity_context: &ReviewRowMetadata.activity_context/1,
      generic_review_import_action: &GenericReviewActionPolicy.resolve/1,
      normalize_provider_result_artifact_fields: &ProviderResult.normalize_artifact_fields/1,
      operational_readiness_adapter_boundary_context:
        &OperationalReadinessContext.adapter_boundary/1,
      operational_readiness_scheduler_handoff_context:
        &OperationalReadinessContext.scheduler_handoff/1,
      operational_readiness_operator_training_context:
        &OperationalReadinessContext.operator_training/1,
      operational_readiness_resource_context: &OperationalReadinessContext.resource/1,
      provider_result_artifact_value: &ProviderResult.artifact_value/1,
      source_review_action: &ReviewRowMetadata.action/1
    }
  end
end
