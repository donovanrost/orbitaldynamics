defmodule Orbital.Campaign.Planner.StrategicScoreTerms do
  @moduledoc false

  alias Orbital.CampaignEvidence.Families.RiskKinds

  alias Orbital.{
    CampaignEvidence.ScalarValues,
    Campaign.Planner.StrategyMetrics
  }

  @kinds ~w(
    contact_allocation
    provider_reservation_request
    station_reservation_conflict
    candidate_diff
    timeline_diff
    link_capacity
    contact_intent
    contact_contention
    operational_readiness
    contact_filter
    command_window
    objective_gap
    timeline_feedback
    operational_timeline
    maneuver_review
    operator_training
    import_readiness
    quality_gate
    approval_boundary
    timeline_integrity
    timeline_dependency_impact
    timeline_publication
    timeline_transition_application
    timeline_activity_state
    timeline_lifecycle
    timeline_precondition
    timeline_preservation
    timeline
    storage_downlink
    resource_projection
    resource_filter
    resource_availability
    resource_margin
    battery_depletion
    station_calendar
    station_reservation_expiration
    candidate_rejection
    provider_counteroffer
    model_acceptance
    validation_safety_case
    schema_validation
    refresh_budget
    refresh_freshness
    validation_refresh
    relay_data_path
    execution_feedback
  )a
  def kinds, do: @kinds
  def classifier, do: RiskKinds.classifier(@kinds)

  def build(
        candidate_plan,
        repair_result,
        risk_indicators,
        branch,
        request,
        resource_impacts,
        feedback_adjustments,
        approval_count,
        classifier
      ) do
    policy = request.strategy_policy
    activities = candidate_plan["activities"]
    repair_score_terms = Map.get(repair_result, "score_terms", %{})
    counts = classifier.(risk_indicators)
    generic_risk_count = max(length(risk_indicators) - Enum.sum(counts), 0)

    mission_value_score =
      activities
      |> Enum.map(&candidate_score/1)
      |> Enum.sum()
      |> Kernel.*(policy.mission_value_weight)

    coverage_score = StrategyMetrics.target_count(activities) * policy.coverage_weight
    revisit_score = StrategyMetrics.revisit_count(activities) * policy.revisit_weight
    latency_penalty = -StrategyMetrics.collection_latency_s(activities) * policy.latency_weight

    downlink_completion_score =
      StrategyMetrics.downlink_completion_ratio(activities, request) *
        policy.downlink_completion_weight

    fuel_preservation_score =
      fuel_preservation_score(branch, request) * policy.fuel_preservation_weight

    schedule_stability_penalty =
      StrategyMetrics.schedule_stability_penalty(repair_score_terms) *
        policy.schedule_stability_weight

    asset_balance_score =
      StrategyMetrics.asset_balance_score(activities) * policy.asset_balance_weight

    priority_commitment_score =
      StrategyMetrics.priority_commitment_score(activities, request) *
        policy.priority_commitment_weight

    resource_score =
      ScalarValues.numeric_or_nil(Map.get(resource_impacts, "score_adjustment")) || 0.0

    feedback_adjustment_score =
      ScalarValues.numeric_or_nil(Map.get(feedback_adjustments, "score_adjustment")) || 0.0

    penalties = Enum.map(counts, &(-&1 * policy.risk_weight))

    risk_penalty = -generic_risk_count * policy.risk_weight
    approval_load_penalty = -approval_count * policy.approval_load_weight

    raw_score =
      mission_value_score + coverage_score + revisit_score + latency_penalty +
        downlink_completion_score + fuel_preservation_score + schedule_stability_penalty +
        asset_balance_score + priority_commitment_score + resource_score +
        feedback_adjustment_score

    raw_score =
      Enum.reduce(penalties, raw_score, &(&2 + &1)) + risk_penalty + approval_load_penalty

    probability = Map.get(branch, "probability", 1.0)
    expected_score = raw_score * probability * policy.probability_weight

    pressure_terms =
      Map.new(Enum.zip(@kinds, penalties), fn {kind, penalty} ->
        {"#{kind}_pressure_penalty", penalty}
      end)

    Map.merge(pressure_terms, %{
      "mission_value_score" => mission_value_score,
      "coverage_score" => coverage_score,
      "revisit_score" => revisit_score,
      "latency_penalty" => latency_penalty,
      "downlink_completion_score" => downlink_completion_score,
      "fuel_preservation_score" => fuel_preservation_score,
      "schedule_stability_penalty" => schedule_stability_penalty,
      "asset_balance_score" => asset_balance_score,
      "priority_commitment_score" => priority_commitment_score,
      "resource_score" => resource_score,
      "feedback_adjustment_score" => feedback_adjustment_score,
      "risk_penalty" => risk_penalty,
      "approval_load_penalty" => approval_load_penalty,
      "raw_score" => raw_score,
      "branch_probability" => probability,
      "expected_score" => expected_score
    })
  end

  defp candidate_score(candidate),
    do: ScalarValues.numeric_or_nil(Map.get(candidate, "score")) || 0.0

  defp fuel_preservation_score(branch, request) do
    fuel_mode? = Enum.any?(branch["events"], &(&1["type"] == "fuel_preservation_mode"))

    fuel_margin =
      request.mission_state
      |> get_in(["resources", "fuel_margin"])
      |> case do
        nil -> 1.0
        value -> value
      end

    if fuel_mode?, do: fuel_margin, else: fuel_margin * 0.25
  end
end
