defmodule Orbital.Replanning.Contracts.StrategyRecommendationEligibilityContracts do
  @moduledoc """
  Replay rules of `recommendation_eligibility` in `campaign_strategy.v4`: the evaluations must
  re-derive from the enclosing branches, policy decisions and source evidence registry. Shape
  (types, closed objects, patterns, enums, constants) is declared in
  `Orbital.Replanning.CampaignStrategySpec`, not checked here.
  """

  alias Orbital.Replanning.StrategyRecommendationEligibility
  alias Orbital.Campaign.Planner.HardFeasibility
  alias Orbital.CampaignEvidence.SourceEvidenceRegistry
  alias Orbital.Artifact.{JsonSafety, StableIdValidation}

  import Orbital.Artifact.PrimitiveValidation, only: [error: 2]

  def validate(issues, artifact) do
    case Map.get(artifact, "recommendation_eligibility") do
      nil ->
        issues

      %{} = eligibility ->
        validate_hard(issues, artifact, eligibility)

      _eligibility ->
        [error("$.recommendation_eligibility", "must be an object") | issues]
    end
  end

  defp validate_hard(issues, artifact, eligibility) do
    case JsonSafety.errors(eligibility, "$.recommendation_eligibility") do
      [] -> validate_json_safe_hard(issues, artifact, eligibility)
      json_issues -> json_issues ++ issues
    end
  end

  defp validate_json_safe_hard(issues, artifact, eligibility) do
    branches = proper_map_list(Map.get(artifact, "branches"))
    evaluations = proper_map_list(Map.get(eligibility, "evaluations"))

    issues =
      issues
      |> then(fn acc ->
        validate_proper_stable_id_list(
          acc,
          "$.recommendation_eligibility.eligible_ranked_branch_ids",
          eligibility["eligible_ranked_branch_ids"]
        )
      end)
      |> ensure(
        is_list(evaluations),
        "$.recommendation_eligibility.evaluations",
        "must contain only objects"
      )
      |> ensure(
        is_list(branches),
        "$.branches",
        "must contain only objects when hard recommendation eligibility is enabled"
      )
      |> ensure(
        eligibility["model_limits"] == StrategyRecommendationEligibility.model_limits(),
        "$.recommendation_eligibility.model_limits",
        "must retain exact hard recommendation eligibility limits"
      )
      |> validate_registry(eligibility)
      |> validate_evaluations(branches, evaluations, eligibility)

    validate_artifact_bindings(issues, artifact, eligibility, evaluations)
  end

  defp validate_evaluations(issues, branches, evaluations, eligibility) do
    if is_list(branches) and is_list(evaluations) do
      expected_branch_ids = Enum.map(branches, & &1["branch_id"])
      evaluation_branch_ids = Enum.map(evaluations, & &1["branch_id"])

      issues
      |> ensure(
        eligibility["branch_count"] == length(branches),
        "$.recommendation_eligibility.branch_count",
        "must match enclosing branch count"
      )
      |> ensure(
        evaluation_branch_ids == expected_branch_ids,
        "$.recommendation_eligibility.evaluations",
        "must match enclosing score-ordered branches exactly"
      )
      |> then(fn acc ->
        branches
        |> Enum.zip(evaluations)
        |> Enum.with_index()
        |> Enum.reduce(acc, fn {{branch, evaluation}, index}, nested_acc ->
          validate_evaluation(nested_acc, branch, evaluation, eligibility, index)
        end)
      end)
      |> validate_eligibility_summary(evaluations, eligibility)
    else
      issues
    end
  end

  defp validate_evaluation(issues, branch, evaluation, eligibility, index) do
    path = "$.recommendation_eligibility.evaluations[#{index}]"
    policy_decision = map_or_empty(branch["policy_decision"])
    policy_blocked? = policy_decision["classification"] == "blocked_by_policy"
    hard = map_or_empty(evaluation["hard_feasibility"])
    hard_eligible? = hard["eligible"] == true
    expected_status = evaluation_status(hard_eligible?, policy_blocked?)
    expected_eligible = hard_eligible? and not policy_blocked?
    expected_policy_blocker = if(policy_blocked?, do: policy_decision, else: :null)
    expected_reasons = blocker_reasons(hard, policy_decision, policy_blocked?)

    issues
    |> ensure(
      is_map(branch["policy_decision"]),
      "$.branches[#{index}].policy_decision",
      "must be an object when hard recommendation eligibility is enabled"
    )
    |> ensure(
      evaluation["branch_id"] == branch["branch_id"],
      path <> ".branch_id",
      "must match the enclosing branch"
    )
    |> ensure(
      numbers_equal?(evaluation["score"], branch["score"]),
      path <> ".score",
      "must match the enclosing branch score"
    )
    |> ensure(
      evaluation["branch_score_term_identity"] == parameter_identity(branch["score_terms"]),
      path <> ".branch_score_term_identity",
      "must bind the exact computed branch score terms"
    )
    |> ensure(
      evaluation["status"] == expected_status,
      path <> ".status",
      "must derive from hard feasibility and branch policy decision"
    )
    |> ensure(
      evaluation["eligible"] == expected_eligible,
      path <> ".eligible",
      "must require both hard feasibility and a non-blocked policy decision"
    )
    |> ensure(
      values_equal?(evaluation["policy_blocker"], expected_policy_blocker),
      path <> ".policy_blocker",
      "must exactly copy the authority-derived enclosing branch policy decision when blocked"
    )
    |> ensure(
      evaluation["blocker_reasons"] == expected_reasons,
      path <> ".blocker_reasons",
      "must exactly summarize hard-feasibility and authority/policy blockers"
    )
    |> validate_hard_feasibility(path, branch, hard, eligibility)
  end

  defp validate_hard_feasibility(issues, path, branch, hard, eligibility) do
    registry = map_or_empty(eligibility["source_evidence_registry"])

    registry_entry =
      registry |> Map.get("entries") |> map_or_empty() |> Map.get(branch["branch_id"])

    expected_identity = parameter_identity(branch["score_terms"])
    blockers = proper_map_list(hard["blockers"])
    blocker_reasons = if is_list(blockers), do: Enum.map(blockers, & &1["reason"]), else: nil
    eligible = hard["eligible"]

    issues
    |> validate_registry_entry_copy(path, hard, registry_entry)
    |> ensure(
      hard["alternative_id"] == branch["branch_id"],
      path <> ".hard_feasibility.alternative_id",
      "must bind to the exact branch"
    )
    |> ensure(
      hard_parameter_identity_valid?(hard, expected_identity),
      path <> ".hard_feasibility.parameter_content_identity",
      "must match the branch score terms or retain the typed missing/mismatch blocker"
    )
    |> ensure(
      hard["source_evidence_registry_id"] == registry["id"],
      path <> ".hard_feasibility.source_evidence_registry_id",
      "must match the declared source evidence registry"
    )
    |> ensure(
      hard["model_limits"] == HardFeasibility.evaluation_model_limits(),
      path <> ".hard_feasibility.model_limits",
      "must retain typed hard-feasibility limits"
    )
    |> ensure(
      is_boolean(eligible) and
        hard["status"] == if(eligible, do: "feasible", else: "infeasible"),
      path <> ".hard_feasibility.status",
      "must match hard-feasibility eligibility"
    )
    |> ensure(
      is_list(blockers) and blocker_reasons == hard["blocker_reasons"],
      path <> ".hard_feasibility.blocker_reasons",
      "must exactly summarize retained blockers"
    )
    |> ensure(
      (eligible == true and blockers == []) or
        (eligible == false and is_list(blockers) and blockers != []),
      path <> ".hard_feasibility.blockers",
      "must retain blockers exactly when infeasible"
    )
  end

  defp validate_eligibility_summary(issues, evaluations, eligibility) do
    eligible = Enum.filter(evaluations, &(&1["eligible"] == true))
    rejected = Enum.reject(evaluations, &(&1["eligible"] == true))
    eligible_ids = Enum.map(eligible, & &1["branch_id"])
    selected_id = eligible_ids |> List.first() |> null()
    status = if eligible == [], do: "no_recommendable_branch", else: "recommendable"
    expected_counterfactual = rejected |> List.first() |> counterfactual()

    issues
    |> ensure(
      eligibility["eligible_count"] == length(eligible),
      "$.recommendation_eligibility.eligible_count",
      "must match eligible evaluations"
    )
    |> ensure(
      eligibility["rejected_count"] == length(rejected),
      "$.recommendation_eligibility.rejected_count",
      "must match rejected evaluations"
    )
    |> ensure(
      eligibility["eligible_ranked_branch_ids"] == eligible_ids,
      "$.recommendation_eligibility.eligible_ranked_branch_ids",
      "must rank only eligible branches by score descending then branch_id ascending"
    )
    |> ensure(
      values_equal?(eligibility["selected_branch_id"], selected_id),
      "$.recommendation_eligibility.selected_branch_id",
      "must identify the first eligible branch or JSON null"
    )
    |> ensure(
      eligibility["status"] == status,
      "$.recommendation_eligibility.status",
      "must match whether an eligible branch exists"
    )
    |> ensure(
      values_equal?(eligibility["counterfactual"], expected_counterfactual),
      "$.recommendation_eligibility.counterfactual",
      "must retain the highest-scoring rejected branch as review-only evidence"
    )
  end

  defp validate_artifact_bindings(issues, artifact, eligibility, evaluations) do
    recommendation = map_or_empty(artifact["recommendation"])

    comparison_rows =
      artifact
      |> Map.get("branch_comparison_report")
      |> map_or_empty()
      |> Map.get("rows")
      |> proper_map_list()

    review_rows =
      artifact
      |> Map.get("operator_review_package")
      |> map_or_empty()
      |> Map.get("rows")
      |> proper_map_list()

    manifest_rows =
      artifact
      |> Map.get("scheduler_handoff_manifest")
      |> map_or_empty()
      |> Map.get("rows")
      |> proper_map_list()

    issues
    |> ensure(
      is_map(artifact["branch_comparison_report"]),
      "$.branch_comparison_report",
      "must be an object when hard recommendation eligibility is enabled"
    )
    |> ensure(
      values_equal?(recommendation["recommended_branch_id"], eligibility["selected_branch_id"]),
      "$.recommendation.recommended_branch_id",
      "must match recommendation eligibility selection"
    )
    |> ensure(
      recommendation["ranked_branch_ids"] == eligibility["eligible_ranked_branch_ids"],
      "$.recommendation.ranked_branch_ids",
      "must match the eligible branch ranking"
    )
    |> ensure(
      recommendation_counterfactual(recommendation) == eligibility["counterfactual"],
      "$.recommendation.counterfactual",
      "must match recommendation eligibility counterfactual evidence"
    )
    |> validate_comparison_bindings(comparison_rows, evaluations)
    |> validate_counterfactual_projections(
      eligibility,
      comparison_rows,
      review_rows,
      manifest_rows
    )
  end

  defp validate_counterfactual_projections(
         issues,
         eligibility,
         comparison_rows,
         review_rows,
         manifest_rows
       ) do
    case eligibility["counterfactual"] do
      %{"branch_id" => branch_id} ->
        issues
        |> validate_counterfactual_comparison_row(comparison_rows, branch_id)
        |> validate_counterfactual_review_rows(review_rows, branch_id)
        |> validate_counterfactual_manifest_rows(manifest_rows, branch_id)
        |> validate_no_selected_projection(eligibility, review_rows, manifest_rows)

      _counterfactual ->
        validate_no_selected_projection(issues, eligibility, review_rows, manifest_rows)
    end
  end

  defp validate_no_selected_projection(
         issues,
         %{"status" => "no_recommendable_branch"},
         review_rows,
         manifest_rows
       ) do
    recommendation_reviews =
      if is_list(review_rows),
        do: Enum.filter(review_rows, &(&1["review_type"] == "strategy_recommendation")),
        else: []

    selected_imports =
      if is_list(manifest_rows) do
        Enum.filter(manifest_rows, fn row ->
          row["source_review_type"] == "strategy_recommendation" or
            row["import_action"] == "import_strategy_recommendation"
        end)
      else
        []
      end

    issues
    |> ensure(
      recommendation_reviews == [],
      "$.operator_review_package.rows",
      "must not emit a selected recommendation review without a recommendable branch"
    )
    |> ensure(
      selected_imports == [],
      "$.scheduler_handoff_manifest.rows",
      "must not emit a selected recommendation import without a recommendable branch"
    )
  end

  defp validate_no_selected_projection(issues, _eligibility, _review_rows, _manifest_rows),
    do: issues

  defp validate_counterfactual_comparison_row(issues, rows, branch_id) when is_list(rows) do
    case Enum.find(rows, &(&1["branch_id"] == branch_id)) do
      %{} = row ->
        ensure(
          issues,
          row["recommendation_counterfactual"] == true,
          "$.branch_comparison_report.rows",
          "must mark the retained rejected branch as the recommendation counterfactual"
        )

      _row ->
        issues
    end
  end

  defp validate_counterfactual_comparison_row(issues, _rows, _branch_id), do: issues

  defp validate_counterfactual_review_rows(issues, rows, branch_id) when is_list(rows) do
    counterfactual_rows =
      Enum.filter(rows, fn row ->
        row["review_type"] == "strategy_tradeoff" and row["branch_id"] == branch_id and
          row["recommendation_counterfactual"] == true
      end)

    issues
    |> ensure(
      length(counterfactual_rows) == 1,
      "$.operator_review_package.rows",
      "must retain exactly one review-only strategy-tradeoff counterfactual row"
    )
    |> validate_non_importable_rows(
      counterfactual_rows,
      "$.operator_review_package.rows",
      scheduler_handoff_status?: true,
      import_status?: false
    )
  end

  defp validate_counterfactual_review_rows(issues, _rows, _branch_id), do: issues

  defp validate_counterfactual_manifest_rows(issues, rows, branch_id) when is_list(rows) do
    counterfactual_rows =
      Enum.filter(rows, fn row ->
        row["branch_id"] == branch_id and row["recommendation_counterfactual"] == true and
          row["source_review_type"] in ["strategy_branch_comparison", "strategy_tradeoff"]
      end)

    source_types = Enum.map(counterfactual_rows, & &1["source_review_type"])

    issues
    |> ensure(
      Enum.sort(source_types) == ["strategy_branch_comparison", "strategy_tradeoff"],
      "$.scheduler_handoff_manifest.rows",
      "must retain exactly the branch and strategy-tradeoff counterfactual rows"
    )
    |> validate_non_importable_rows(
      counterfactual_rows,
      "$.scheduler_handoff_manifest.rows",
      scheduler_handoff_status?: true,
      import_status?: true
    )
  end

  defp validate_counterfactual_manifest_rows(issues, _rows, _branch_id), do: issues

  defp validate_non_importable_rows(issues, rows, path, opts) do
    Enum.reduce(rows, issues, fn row, acc ->
      acc
      |> ensure(row["review_only"] == true, path, "counterfactual rows must be review-only")
      |> ensure(row["importable"] == false, path, "counterfactual rows must be non-importable")
      |> ensure(
        not Keyword.get(opts, :scheduler_handoff_status?) or
          row["scheduler_handoff_status"] == "not_applicable",
        path,
        "counterfactual rows must have non-importable scheduler status"
      )
      |> ensure(
        row["has_scheduler_handoff"] == false,
        path,
        "counterfactual rows must not claim a scheduler handoff"
      )
      |> ensure(
        not Keyword.get(opts, :import_status?) or row["import_status"] == "not_applicable",
        path,
        "counterfactual manifest rows must not be ready for import"
      )
    end)
  end

  defp validate_comparison_bindings(issues, rows, evaluations)
       when is_list(rows) and is_list(evaluations) and length(rows) == length(evaluations) do
    rows
    |> Enum.zip(evaluations)
    |> Enum.with_index()
    |> Enum.reduce(issues, fn {{row, evaluation}, index}, acc ->
      path = "$.branch_comparison_report.rows[#{index}]"

      acc
      |> ensure(
        row["recommendation_eligibility_status"] == evaluation["status"],
        path <> ".recommendation_eligibility_status",
        "must match recommendation eligibility evaluation"
      )
      |> ensure(
        row["recommendation_eligible"] == evaluation["eligible"],
        path <> ".recommendation_eligible",
        "must match recommendation eligibility evaluation"
      )
      |> ensure(
        row["recommendation_hard_feasibility"] == evaluation["hard_feasibility"],
        path <> ".recommendation_hard_feasibility",
        "must retain exact typed hard-feasibility evidence"
      )
      |> ensure(
        values_equal?(row["recommendation_policy_blocker"], evaluation["policy_blocker"]),
        path <> ".recommendation_policy_blocker",
        "must retain exact authority-derived policy blocker evidence"
      )
      |> ensure(
        row["recommendation_blocker_reasons"] == evaluation["blocker_reasons"],
        path <> ".recommendation_blocker_reasons",
        "must retain exact blocker reasons"
      )
    end)
  end

  defp validate_comparison_bindings(issues, _rows, _evaluations), do: issues

  defp validate_registry(issues, eligibility) do
    ensure(
      issues,
      canonical_registry?(map_or_empty(eligibility["source_evidence_registry"])),
      "$.recommendation_eligibility.source_evidence_registry.id",
      "must be recomputable from the exact canonical source evidence registry entries"
    )
  end

  defp canonical_registry?(registry) when is_map(registry) do
    SourceEvidenceRegistry.normalize!(registry) == registry
  rescue
    _error -> false
  end

  defp validate_registry_entry_copy(issues, path, hard, %{} = entry) do
    issues
    |> ensure(
      hard["parameter_revision"] == entry["parameter_revision"],
      path <> ".hard_feasibility.parameter_revision",
      "must match the bound source evidence registry entry"
    )
    |> ensure(
      hard["parameter_content_identity"] == entry["parameter_content_identity"],
      path <> ".hard_feasibility.parameter_content_identity",
      "must match the bound source evidence registry entry"
    )
    |> validate_registry_binding_expected_id(
      path,
      hard,
      "resource_state_trace",
      entry["resource_state_trace_id"]
    )
    |> validate_registry_binding_expected_id(
      path,
      hard,
      "downlink_link_budget",
      entry["downlink_link_budget_id"]
    )
  end

  defp validate_registry_entry_copy(issues, path, hard, _entry) do
    issues
    |> ensure(
      nullish?(hard["parameter_revision"]),
      path <> ".hard_feasibility.parameter_revision",
      "must be JSON null without a source evidence registry entry"
    )
    |> ensure(
      nullish?(hard["parameter_content_identity"]),
      path <> ".hard_feasibility.parameter_content_identity",
      "must be JSON null without a source evidence registry entry"
    )
  end

  defp validate_registry_binding_expected_id(issues, path, hard, field, expected_id) do
    case hard |> Map.get("evidence_bindings") |> map_or_empty() |> Map.get(field) do
      %{} = binding ->
        ensure(
          issues,
          binding["expected_id"] == expected_id,
          path <> ".hard_feasibility.evidence_bindings.#{field}.expected_id",
          "must match the bound source evidence registry entry"
        )

      _binding ->
        issues
    end
  end

  defp evaluation_status(true, false), do: "eligible"
  defp evaluation_status(false, false), do: "infeasible"
  defp evaluation_status(true, true), do: "policy_blocked"
  defp evaluation_status(false, true), do: "infeasible_and_policy_blocked"

  defp blocker_reasons(hard, policy_decision, policy_blocked?) do
    hard_reasons = if is_list(hard["blocker_reasons"]), do: hard["blocker_reasons"], else: []

    policy_reasons =
      if policy_blocked? do
        rule_reasons =
          policy_decision
          |> Map.get("rule_matches", [])
          |> proper_map_list()
          |> case do
            rows when is_list(rows) ->
              rows
              |> Enum.filter(&(&1["classification"] == "blocked_by_policy"))
              |> Enum.map(&(&1["reason"] || &1["rule_id"]))

            _rows ->
              []
          end

        [
          "blocked_by_policy",
          policy_decision
          |> Map.get("authority_context_evaluation")
          |> map_or_empty()
          |> Map.get("reason_code")
          | rule_reasons
        ]
      else
        []
      end

    (hard_reasons ++ policy_reasons)
    |> Enum.filter(&is_binary/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp parameter_identity(score_terms) when is_map(score_terms) do
    SourceEvidenceRegistry.parameter_content_identity(score_terms)
  rescue
    _error -> :invalid
  end

  defp parameter_identity(_score_terms), do: :invalid

  defp recommendation_counterfactual(%{"counterfactual" => counterfactual}), do: counterfactual
  defp recommendation_counterfactual(_recommendation), do: :null

  defp counterfactual(nil), do: :null

  defp counterfactual(evaluation) do
    evaluation
    |> Map.put("review_only", true)
    |> Map.put("importable", false)
  end

  defp proper_map_list(values) when is_list(values) do
    if proper_list?(values) and Enum.all?(values, &is_map/1), do: values
  end

  defp proper_map_list(_values), do: nil

  defp map_or_empty(%{} = map), do: map
  defp map_or_empty(_value), do: %{}

  defp null(nil), do: :null
  defp null(value), do: value
  defp nullish?(value), do: value in [nil, :null]

  defp hard_parameter_identity_valid?(hard, expected_identity) do
    reasons = if is_list(hard["blocker_reasons"]), do: hard["blocker_reasons"], else: []

    values_equal?(hard["parameter_content_identity"], expected_identity) or
      (nullish?(hard["parameter_content_identity"]) and
         "missing_source_evidence_registry_entry" in reasons) or
      "parameter_content_identity_registry_mismatch" in reasons
  end

  defp numbers_equal?(left, right) when is_number(left) and is_number(right),
    do: abs(left - right) <= 1.0e-9

  defp numbers_equal?(_left, _right), do: false

  defp values_equal?(left, right), do: normalize_nulls(left) == normalize_nulls(right)
  defp normalize_nulls(:null), do: nil

  defp normalize_nulls(%{} = map),
    do: Map.new(map, fn {key, value} -> {key, normalize_nulls(value)} end)

  defp normalize_nulls(values) when is_list(values) do
    if proper_list?(values),
      do: Enum.map(values, &normalize_nulls/1),
      else: :invalid_improper_list
  end

  defp normalize_nulls(value), do: value

  defp validate_proper_stable_id_list(issues, path, values) do
    if proper_list?(values) do
      StableIdValidation.validate_stable_id_list(issues, path, values)
    else
      [error(path, "must be a proper list") | issues]
    end
  end

  defp proper_list?(values) when is_list(values) do
    _length = length(values)
    true
  rescue
    ArgumentError -> false
  end

  defp proper_list?(_values), do: false

  defp ensure(issues, true, _path, _message), do: issues
  defp ensure(issues, false, path, message), do: [error(path, message) | issues]
end
