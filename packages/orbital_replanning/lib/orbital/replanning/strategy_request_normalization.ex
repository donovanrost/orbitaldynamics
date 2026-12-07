defmodule Orbital.Replanning.StrategyRequestNormalization do
  @moduledoc false

  alias Orbital.Artifact.Encoding
  alias Orbital.CampaignEvidence.RowFields

  alias Orbital.{
    CampaignEvidence.ActivityTiming,
    Replanning.BranchGenerationPolicy,
    ReplanningEvidence.CandidateRefreshNormalization,
    ReplanningEvidence.CandidateRefreshOperationalFeedback,
    Replanning.DerivedBranchOrchestration,
    ReplanningEvidence.MissionStateNormalization,
    ReplanningEvidence.OperationalFeedbackAggregation,
    ReplanningEvidence.OperationalFeedbackProvenance,
    ReplanningEvidence.RealizedActivitiesOperationalFeedback,
    Replanning.RepairPolicySemantics,
    ReplanningEvidence.RepairRealizedState,
    Replanning.RepairRequestNormalization,
    CampaignEvidence.ScalarValues,
    ReplanningEvidence.StrategyBranchNormalization,
    ReplanningEvidence.StrategyPolicyNormalization,
    CampaignEvidence.StrategyPriorPlanCandidates,
    Replanning.StrategyRecommendationEligibility
  }

  alias Orbital.CampaignEvidence.Feedback.Normalization

  def normalize(request) do
    prior_plan =
      RowFields.get_key(request, :prior_plan) ||
        RowFields.get_key(request, :campaign_plan) ||
        RowFields.get_key(request, :source_plan)

    prior_plan = StrategyPriorPlanCandidates.normalize(prior_plan)

    current_epoch_s =
      ScalarValues.numeric!(RowFields.get_key(request, :current_epoch_s), "current_epoch_s")

    mission_state =
      request
      |> RowFields.get_key(:mission_state)
      |> MissionStateNormalization.normalize()

    branches =
      request
      |> RowFields.get_key(:branches)
      |> StrategyBranchNormalization.normalize_branches()

    branch_generation_policy = BranchGenerationPolicy.build(request)

    candidate_refresh =
      CandidateRefreshNormalization.artifact(
        RowFields.get_key(request, :candidate_refresh) ||
          RowFields.get_key(request, :refreshed_candidates)
      )

    explicit_operational_feedback = RowFields.get_key(request, :operational_feedback)
    prior_operational_feedback = OperationalFeedbackAggregation.prior_plan(prior_plan)

    candidate_refresh_operational_feedback =
      CandidateRefreshOperationalFeedback.feedback(candidate_refresh)

    realized_activities_operational_feedback =
      RealizedActivitiesOperationalFeedback.feedback(mission_state, prior_plan)

    mission_state_operational_feedback =
      OperationalFeedbackAggregation.mission_state(
        mission_state,
        prior_plan,
        realized_activities_operational_feedback
      )

    operational_feedback =
      prior_operational_feedback
      |> Normalization.merge(mission_state_operational_feedback)
      |> Normalization.merge(candidate_refresh_operational_feedback)
      |> Normalization.merge(Normalization.normalize(explicit_operational_feedback))

    operational_feedback_provenance =
      OperationalFeedbackProvenance.build(
        prior_plan,
        mission_state,
        candidate_refresh,
        explicit_operational_feedback,
        realized_activities_operational_feedback,
        operational_feedback
      )

    branches =
      DerivedBranchOrchestration.merge(
        branches,
        prior_plan,
        mission_state,
        operational_feedback,
        operational_feedback_provenance,
        branch_generation_policy
      )

    strategic_policy =
      request
      |> RowFields.get_key(:strategy_policy)
      |> StrategyPolicyNormalization.strategy()

    approval_policy =
      request
      |> RowFields.get_key(:approval_policy)
      |> StrategyPolicyNormalization.approval()

    raw_approval_policy = RowFields.get_key(request, :approval_policy)
    approval_policy_supplied? = not is_nil(raw_approval_policy)

    {authority_context_mode_supplied?, authority_context_mode} =
      authority_option(request, :authority_context_mode, &Encoding.encode_value/1)

    {authority_context_supplied?, authority_context} =
      authority_option(request, :authority_context, & &1)

    recommendation_eligibility =
      StrategyRecommendationEligibility.normalize_request_option(request)

    repair_policy =
      request
      |> RowFields.get_key(:repair_policy)
      |> RepairPolicySemantics.normalize()

    %{
      prior_plan: prior_plan,
      mission_state: mission_state,
      realized_state:
        RepairRealizedState.normalize(RowFields.get_key(request, :realized_state) || %{}),
      current_epoch_s: current_epoch_s,
      remaining_horizon:
        ActivityTiming.remaining_horizon(
          prior_plan,
          RowFields.get_key(request, :remaining_horizon) ||
            Map.get(mission_state, "remaining_horizon"),
          current_epoch_s
        ),
      branches: branches,
      branch_generation_policy: branch_generation_policy,
      strategy_policy: strategic_policy,
      approval_policy: approval_policy,
      approval_policy_source: Encoding.stringify_keys(raw_approval_policy || %{}),
      approval_policy_supplied?: approval_policy_supplied?,
      authority_context_mode: authority_context_mode,
      authority_context: authority_context,
      authority_context_mode_supplied?: authority_context_mode_supplied?,
      authority_context_supplied?: authority_context_supplied?,
      recommendation_eligibility: recommendation_eligibility,
      repair_policy: repair_policy,
      scoring_policy: Encoding.stringify_keys(RowFields.get_key(request, :scoring_policy) || %{}),
      candidate_refresh: candidate_refresh,
      operational_feedback: operational_feedback,
      operational_feedback_provenance: operational_feedback_provenance,
      generated_at:
        RepairRequestNormalization.normalize_generated_at(
          RowFields.get_key(request, :generated_at) || DateTime.utc_now()
        ),
      metadata: Encoding.stringify_keys(RowFields.get_key(request, :metadata) || %{})
    }
  end

  defp authority_option(request, key, normalize) do
    atom_value = Map.fetch(request, key)
    string_value = Map.fetch(request, Atom.to_string(key))

    case {atom_value, string_value} do
      {:error, :error} ->
        {false, nil}

      {{:ok, value}, :error} ->
        {true, normalize.(value)}

      {:error, {:ok, value}} ->
        {true, normalize.(value)}

      {{:ok, atom_alias}, {:ok, string_alias}} ->
        normalized_atom_alias = normalize.(atom_alias)
        normalized_string_alias = normalize.(string_alias)

        if normalized_atom_alias == normalized_string_alias do
          {true, normalized_atom_alias}
        else
          {true,
           {:ambiguous_option, Atom.to_string(key),
            [normalized_atom_alias, normalized_string_alias]}}
        end
    end
  end
end
