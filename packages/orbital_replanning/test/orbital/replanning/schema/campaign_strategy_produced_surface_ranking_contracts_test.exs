defmodule Orbital.Replanning.Schema.CampaignStrategyProducedSurfaceRankingContractsTest do
  use Orbital.Replanning.Schema.CampaignStrategyProducedSurfaceCase, async: true

  alias Orbital.Replanning.Contracts.CampaignStrategyProducedSurfaceContracts

  @produced_fields ~w(
    source_repair_id
    score_term_report
    objective_tradeoff_report
    pareto_frontier_report
    operational_feedback_provenance
    scheduler_handoff_manifest
  )

  test "validates the complete checked V3 produced top-level surface", %{strategy: strategy} do
    assert {:ok, schema} = Orbital.Artifact.JsonExport.json_schema("campaign_strategy.v4")
    declared_fields = schema["properties"] |> Map.keys() |> MapSet.new()

    assert {:ok, inferred_report} = Orbital.Artifact.Catalog.validate(strategy)

    assert {:ok, explicit_report} =
             Orbital.Artifact.Catalog.validate(strategy, contract: "campaign_strategy.v4")

    assert inferred_report == explicit_report
    assert inferred_report["schema_contract"] == "campaign_strategy.v4"
    assert inferred_report["status"] == "pass"

    assert strategy
           |> Map.keys()
           |> MapSet.new()
           |> MapSet.subset?(declared_fields)
  end

  test "keeps produced-surface fields optional for older strategies", %{strategy: strategy} do
    artifact = Map.drop(strategy, @produced_fields)

    assert {:ok, %{"schema_contract" => "campaign_strategy.v4"}} =
             Orbital.Artifact.Catalog.validate(artifact)
  end

  test "rejects CampaignStrategy branch metadata drift", %{strategy: strategy} do
    nonbaseline_branch_id =
      strategy["branches"]
      |> Enum.find(&(&1["branch_id"] != "baseline"))
      |> Map.fetch!("branch_id")

    invalid_cases = [
      {"$.strategy_metadata.branch_count",
       put_in(strategy, ["strategy_metadata", "branch_count"], 0)},
      {"$.strategy_metadata.baseline_branch_id",
       put_in(
         strategy,
         ["strategy_metadata", "baseline_branch_id"],
         nonbaseline_branch_id
       )}
    ]

    for {expected_path, invalid} <- invalid_cases do
      produced_errors = assert_produced_errors(invalid)
      assert Enum.any?(produced_errors, &(&1["path"] == expected_path))
    end
  end

  test "rejects CampaignStrategy ranked branch eligibility drift", %{rich_strategy: strategy} do
    ranked_branch_ids = strategy["recommendation"]["ranked_branch_ids"]

    blocked_branch_id =
      strategy["branches"]
      |> Enum.find(&(&1["approval_status"] == "blocked_by_policy"))
      |> Map.fetch!("branch_id")

    invalid_cases = [
      ranked_branch_ids ++ [blocked_branch_id],
      Enum.drop(ranked_branch_ids, -1),
      ranked_branch_ids ++ [List.last(ranked_branch_ids)],
      [hd(ranked_branch_ids) | Enum.reverse(tl(ranked_branch_ids))]
    ]

    for invalid_ranked_branch_ids <- invalid_cases do
      invalid =
        put_in(
          strategy,
          ["recommendation", "ranked_branch_ids"],
          invalid_ranked_branch_ids
        )

      produced_errors = assert_produced_errors(invalid)

      assert Enum.any?(
               produced_errors,
               &(&1["path"] == "$.recommendation.ranked_branch_ids")
             )
    end
  end

  test "keeps the producer all-blocked ranking fallback" do
    artifact = %{
      "branches" => [
        %{"branch_id" => "branch:first", "approval_status" => "blocked_by_policy"},
        %{"branch_id" => "branch:second", "approval_status" => "blocked_by_policy"}
      ],
      "recommendation" => %{
        "ranked_branch_ids" => ["branch:first", "branch:second"]
      }
    }

    assert [] == CampaignStrategyProducedSurfaceContracts.validate([], artifact)
  end

  test "rejects CampaignStrategy recommended branch evidence drift", %{strategy: strategy} do
    approval_status_drift =
      strategy
      |> put_in(["recommendation", "approval_status"], "blocked_by_policy")
      |> update_in(["recommendation", "requires_approval"], fn rows ->
        Enum.map(rows, &Map.put(&1, "policy_classification", "blocked_by_policy"))
      end)

    invalid_cases = [
      {"$.recommendation.reason",
       put_in(strategy, ["recommendation", "reason"], "schema_valid_drift")},
      {"$.recommendation.risks_remaining",
       update_in(strategy, ["recommendation", "risks_remaining"], &tl/1)},
      {"$.recommendation.requires_approval",
       put_in(strategy, ["recommendation", "requires_approval"], [])},
      {"$.recommendation.approval_status", approval_status_drift}
    ]

    for {expected_path, invalid} <- invalid_cases do
      produced_errors = assert_produced_errors(invalid)
      assert Enum.any?(produced_errors, &(&1["path"] == expected_path))
    end
  end

  test "accepts every producer recommendation reason" do
    cases = [
      {"auto_approvable", "best_expected_score_within_auto_approval_policy"},
      {"operator_review_required", "best_expected_score_requiring_operator_review"},
      {"blocked_by_policy", "all_branches_blocked_highest_score_reported_for_review"}
    ]

    for {approval_status, reason} <- cases do
      artifact = %{
        "branches" => [
          %{
            "branch_id" => "branch:selected",
            "approval_status" => approval_status,
            "risk_indicators" => [],
            "approval_requirements" => []
          }
        ],
        "recommendation" => %{
          "recommended_branch_id" => "branch:selected",
          "ranked_branch_ids" => ["branch:selected"],
          "approval_status" => approval_status,
          "reason" => reason,
          "risks_remaining" => [],
          "requires_approval" => []
        }
      }

      assert [] == CampaignStrategyProducedSurfaceContracts.validate([], artifact)
    end
  end

  test "rejects CampaignStrategy branch comparison identity drift", %{strategy: strategy} do
    report = strategy["branch_comparison_report"]
    [first, second, third | rest] = report["rows"]

    reordered =
      put_in(
        strategy,
        ["branch_comparison_report", "rows"],
        [first, third, second | rest]
      )

    alternate_recommended_branch_id = second["branch_id"]
    alternate_recommended_score = second["score"]

    alternate_report =
      report
      |> Map.put("recommended_branch_id", alternate_recommended_branch_id)
      |> Map.update!("rows", fn rows ->
        Enum.map(rows, fn row ->
          row
          |> Map.put("selected", row["branch_id"] == alternate_recommended_branch_id)
          |> Map.put(
            "score_delta_from_recommended",
            row["score"] - alternate_recommended_score
          )
        end)
      end)

    invalid_cases = [
      {"$.branch_comparison_report.rows", reordered},
      {"$.branch_comparison_report.recommended_branch_id",
       Map.put(strategy, "branch_comparison_report", alternate_report)},
      {"$.branch_comparison_report.rows[1].id",
       put_in(
         strategy,
         ["branch_comparison_report", "rows", Access.at(1), "id"],
         "branch_comparison:stale_identity"
       )},
      {"$.branch_comparison_report.rows[1].rank",
       update_in(
         strategy,
         ["branch_comparison_report", "rows", Access.at(1), "rank"],
         &(&1 + 10)
       )}
    ]

    for {expected_path, invalid} <- invalid_cases do
      produced_errors = assert_produced_errors(invalid)
      assert Enum.any?(produced_errors, &(&1["path"] == expected_path))
    end
  end

  test "rejects CampaignStrategy branch comparison assumption drift", %{strategy: strategy} do
    assumptions = strategy["branch_comparison_report"]["assumptions"]

    for {field, value} <- assumptions do
      drift = if is_boolean(value), do: not value, else: value <> ".schema_valid_drift"

      invalid =
        put_in(
          strategy,
          ["branch_comparison_report", "assumptions", field],
          drift
        )

      produced_errors = assert_produced_errors(invalid)

      assert Enum.any?(
               produced_errors,
               &(&1["path"] == "$.branch_comparison_report.assumptions.#{field}" and
                   &1["message"] ==
                     "must match the deterministic branch comparison assumption")
             )
    end
  end

  test "rejects CampaignStrategy ranking comparison identity drift", %{strategy: strategy} do
    report = strategy["ranking_comparison_report"]

    for field <- ["source", "objective", "objective_direction", "left_label", "right_label"] do
      invalid =
        put_in(
          strategy,
          ["ranking_comparison_report", field],
          report[field] <> ".schema_valid_drift"
        )

      produced_errors = assert_produced_errors(invalid)

      assert Enum.any?(
               produced_errors,
               &(&1["path"] == "$.ranking_comparison_report.#{field}")
             )
    end

    for {field, value} <- report["assumptions"] do
      drift = if is_boolean(value), do: not value, else: value <> ".schema_valid_drift"
      invalid = put_in(strategy, ["ranking_comparison_report", "assumptions", field], drift)

      produced_errors = assert_produced_errors(invalid)

      assert Enum.any?(
               produced_errors,
               &(&1["path"] == "$.ranking_comparison_report.assumptions.#{field}")
             )
    end
  end

  test "rejects CampaignStrategy score-ranked comparison evidence drift", %{
    strategy: strategy
  } do
    report = strategy["ranking_comparison_report"]
    row = hd(report["rows"])
    right_rank = row["right_rank"] + 100
    right_value = row["right_value"] + 1.0
    left_value = row["left_value"] + 1.0

    coherent_rank_drift =
      strategy
      |> put_in(["ranking_comparison_report", "rows", Access.at(0), "right_rank"], right_rank)
      |> put_in(
        ["ranking_comparison_report", "rows", Access.at(0), "rank_delta"],
        row["left_rank"] - right_rank
      )

    coherent_right_value_drift =
      strategy
      |> put_in(
        ["ranking_comparison_report", "rows", Access.at(0), "right_value"],
        right_value
      )
      |> put_in(
        ["ranking_comparison_report", "rows", Access.at(0), "value_delta"],
        right_value - row["left_value"]
      )

    coherent_left_value_drift =
      strategy
      |> put_in(
        ["ranking_comparison_report", "rows", Access.at(0), "left_value"],
        left_value
      )
      |> put_in(
        ["ranking_comparison_report", "rows", Access.at(0), "value_delta"],
        row["right_value"] - left_value
      )

    coherent_status_drift =
      strategy
      |> put_in(["ranking_comparison_report", "rows", Access.at(0), "status"], "left_only")
      |> put_in(["ranking_comparison_report", "rows", Access.at(0), "right_rank"], nil)
      |> put_in(["ranking_comparison_report", "rows", Access.at(0), "rank_delta"], nil)
      |> put_in(["ranking_comparison_report", "rows", Access.at(0), "right_value"], nil)
      |> put_in(["ranking_comparison_report", "rows", Access.at(0), "value_delta"], nil)
      |> update_in(["ranking_comparison_report", "matched_count"], &(&1 - 1))
      |> update_in(["ranking_comparison_report", "left_only_count"], &(&1 + 1))
      |> update_in(["ranking_comparison_report", "right_count"], &(&1 - 1))

    reordered =
      update_in(strategy, ["ranking_comparison_report", "rows"], fn [first, second | rest] ->
        [second, first | rest]
      end)

    invalid_cases = [
      {"$.ranking_comparison_report.rows[0].scenario_id",
       put_in(
         strategy,
         ["ranking_comparison_report", "rows", Access.at(0), "scenario_id"],
         "stale_branch"
       )},
      {"$.ranking_comparison_report.rows[0].right_rank", coherent_rank_drift},
      {"$.ranking_comparison_report.rows[0].right_value", coherent_right_value_drift},
      {"$.ranking_comparison_report.rows[0].left_value", coherent_left_value_drift},
      {"$.ranking_comparison_report.winner.right_scenario_id",
       put_in(
         strategy,
         ["ranking_comparison_report", "winner", "right_scenario_id"],
         "stale_branch"
       )},
      {"$.ranking_comparison_report.rows[0].scenario_id", reordered},
      {"$.ranking_comparison_report.rows[0].status", coherent_status_drift}
    ]

    for {expected_path, invalid} <- invalid_cases do
      produced_errors = assert_produced_errors(invalid)
      assert Enum.any?(produced_errors, &(&1["path"] == expected_path))
    end
  end

  test "rejects CampaignStrategy Pareto-frontier evidence drift", %{strategy: strategy} do
    report = strategy["pareto_frontier_report"]
    row = hd(report["rows"])

    direction_key = report["objective_directions"] |> Map.keys() |> hd()

    flipped_direction =
      if report["objective_directions"][direction_key] == "maximize",
        do: "minimize",
        else: "maximize"

    coherent_identity_drift =
      strategy
      |> put_in(["pareto_frontier_report", "rows", Access.at(0), "id"], "stale_branch")
      |> put_in(
        ["pareto_frontier_report", "rows", Access.at(0), "scenario_id"],
        "stale_branch"
      )
      |> update_in(["pareto_frontier_report", "frontier_ids"], fn ids ->
        ids
        |> Enum.map(&if(&1 == row["id"], do: "stale_branch", else: &1))
        |> Enum.sort()
      end)

    reordered =
      update_in(strategy, ["pareto_frontier_report", "rows"], fn [first, second | rest] ->
        [second, first | rest]
      end)

    invalid_cases = [
      {"$.pareto_frontier_report.source",
       put_in(strategy, ["pareto_frontier_report", "source"], "schema_valid_drift")},
      {"$.pareto_frontier_report.assumptions",
       update_in(
         strategy,
         ["pareto_frontier_report", "assumptions", "external_solver"],
         &(!&1)
       )},
      {"$.pareto_frontier_report.objective_directions",
       put_in(
         strategy,
         ["pareto_frontier_report", "objective_directions", direction_key],
         flipped_direction
       )},
      {"$.pareto_frontier_report.rows[0].objective_values",
       update_in(
         strategy,
         ["pareto_frontier_report", "rows", Access.at(0), "objective_values", "score"],
         &(&1 + 1.0)
       )},
      {"$.pareto_frontier_report.rows[0].id", coherent_identity_drift},
      {"$.pareto_frontier_report.rows[0].id", reordered},
      {"$.pareto_frontier_report.rows[0].dominates_ids",
       update_in(
         strategy,
         ["pareto_frontier_report", "rows", Access.at(0), "dominates_ids"],
         &(&1 ++ ["stale_branch"])
       )}
    ]

    for {expected_path, invalid} <- invalid_cases do
      produced_errors = assert_produced_errors(invalid)
      assert Enum.any?(produced_errors, &(&1["path"] == expected_path))
    end
  end

  test "rejects CampaignStrategy score-term evidence drift", %{rich_strategy: strategy} do
    row = hd(strategy["score_term_report"]["rows"])

    coherent_identity_drift =
      strategy
      |> put_in(
        ["score_term_report", "rows", Access.at(0), "id"],
        "score_term:stale_branch:1:stale_term"
      )
      |> put_in(
        ["score_term_report", "rows", Access.at(0), "scenario_id"],
        "stale_branch"
      )
      |> put_in(
        ["score_term_report", "rows", Access.at(0), "branch_id"],
        "stale_branch"
      )

    coherent_term_key_drift =
      strategy
      |> put_in(
        ["score_term_report", "rows", Access.at(0), "term_key"],
        "stale_term"
      )
      |> update_in(["score_term_report", "score_term_keys"], fn keys ->
        ["stale_term" | keys] |> Enum.uniq() |> Enum.sort()
      end)

    reordered =
      update_in(strategy, ["score_term_report", "rows"], fn [first, second | rest] ->
        [second, first | rest]
      end)

    invalid_cases = [
      {"$.score_term_report.model",
       put_in(strategy, ["score_term_report", "model"], "ranked_timeline_score_terms")},
      {"$.score_term_report.source",
       put_in(strategy, ["score_term_report", "source"], "schema_valid_drift")},
      {"$.score_term_report.assumptions.policy",
       update_in(
         strategy,
         ["score_term_report", "assumptions", "policy", "risk_weight"],
         &(&1 + 1)
       )},
      {"$.score_term_report.assumptions.scenario_id_represents",
       put_in(
         strategy,
         ["score_term_report", "assumptions", "scenario_id_represents"],
         "stale_identity"
       )},
      {"$.score_term_report.assumptions.score_term_source",
       put_in(
         strategy,
         ["score_term_report", "assumptions", "score_term_source"],
         "stale_source"
       )},
      {"$.score_term_report.rows[0].id", coherent_identity_drift},
      {"$.score_term_report.rows[0].rank",
       update_in(strategy, ["score_term_report", "rows", Access.at(0), "rank"], &(&1 + 1))},
      {"$.score_term_report.rows[0].term_key", coherent_term_key_drift},
      {"$.score_term_report.rows[0].value",
       update_in(strategy, ["score_term_report", "rows", Access.at(0), "value"], &(&1 + 1))},
      {"$.score_term_report.rows[0].timeline_score",
       update_in(
         strategy,
         ["score_term_report", "rows", Access.at(0), "timeline_score"],
         &(&1 + 1)
       )},
      {"$.score_term_report.rows[0].selected",
       update_in(
         strategy,
         ["score_term_report", "rows", Access.at(0), "selected"],
         &(!&1)
       )},
      {"$.score_term_report.rows[0].id", reordered}
    ]

    assert row["selected"]

    for {expected_path, invalid} <- invalid_cases do
      produced_errors = assert_produced_errors(invalid)
      assert Enum.any?(produced_errors, &(&1["path"] == expected_path))
    end
  end

  test "rejects CampaignStrategy objective-tradeoff evidence drift", %{rich_strategy: strategy} do
    row = hd(strategy["objective_tradeoff_report"]["tradeoffs"])
    score_term_key = row["score_terms"] |> Map.keys() |> hd()

    coherent_identity_drift =
      strategy
      |> put_in(
        ["objective_tradeoff_report", "tradeoffs", Access.at(0), "scenario_id"],
        "stale_branch"
      )
      |> put_in(
        ["objective_tradeoff_report", "tradeoffs", Access.at(0), "branch_id"],
        "stale_branch"
      )

    coherent_activity_drift =
      strategy
      |> update_in(
        ["objective_tradeoff_report", "tradeoffs", Access.at(0), "activity_ids"],
        &(&1 ++ ["stale_activity"])
      )
      |> update_in(
        ["objective_tradeoff_report", "tradeoffs", Access.at(0), "activity_count"],
        &(&1 + 1)
      )

    reordered =
      update_in(strategy, ["objective_tradeoff_report", "tradeoffs"], fn [
                                                                           first,
                                                                           second
                                                                           | rest
                                                                         ] ->
        [second, first | rest]
      end)

    invalid_cases = [
      {"$.objective_tradeoff_report.model",
       put_in(
         strategy,
         ["objective_tradeoff_report", "model"],
         "ranked_timeline_score_term_tradeoffs"
       )},
      {"$.objective_tradeoff_report.objective",
       put_in(strategy, ["objective_tradeoff_report", "objective"], "schema valid drift")},
      {"$.objective_tradeoff_report.policy",
       update_in(
         strategy,
         ["objective_tradeoff_report", "policy", "risk_weight"],
         &(&1 + 1)
       )},
      {"$.objective_tradeoff_report.assumptions.source",
       put_in(
         strategy,
         ["objective_tradeoff_report", "assumptions", "source"],
         "schema_valid_drift"
       )},
      {"$.objective_tradeoff_report.assumptions.scenario_id_represents",
       put_in(
         strategy,
         ["objective_tradeoff_report", "assumptions", "scenario_id_represents"],
         "stale_identity"
       )},
      {"$.objective_tradeoff_report.assumptions.score_delta_from_selected",
       put_in(
         strategy,
         ["objective_tradeoff_report", "assumptions", "score_delta_from_selected"],
         "stale_formula"
       )},
      {"$.objective_tradeoff_report.tradeoffs[0].scenario_id", coherent_identity_drift},
      {"$.objective_tradeoff_report.tradeoffs[0].rank",
       update_in(
         strategy,
         ["objective_tradeoff_report", "tradeoffs", Access.at(0), "rank"],
         &(&1 + 1)
       )},
      {"$.objective_tradeoff_report.tradeoffs[0].score",
       update_in(
         strategy,
         ["objective_tradeoff_report", "tradeoffs", Access.at(0), "score"],
         &(&1 + 1)
       )},
      {"$.objective_tradeoff_report.tradeoffs[0].score_delta_from_selected",
       update_in(
         strategy,
         [
           "objective_tradeoff_report",
           "tradeoffs",
           Access.at(0),
           "score_delta_from_selected"
         ],
         &(&1 + 1)
       )},
      {"$.objective_tradeoff_report.tradeoffs[0].activity_count", coherent_activity_drift},
      {"$.objective_tradeoff_report.tradeoffs[0].selected_observation_count",
       update_in(
         strategy,
         [
           "objective_tradeoff_report",
           "tradeoffs",
           Access.at(0),
           "selected_observation_count"
         ],
         &(&1 + 1)
       )},
      {"$.objective_tradeoff_report.tradeoffs[0].selected_contact_count",
       update_in(
         strategy,
         ["objective_tradeoff_report", "tradeoffs", Access.at(0), "selected_contact_count"],
         &(&1 + 1)
       )},
      {"$.objective_tradeoff_report.tradeoffs[0].score_terms",
       update_in(
         strategy,
         [
           "objective_tradeoff_report",
           "tradeoffs",
           Access.at(0),
           "score_terms",
           score_term_key
         ],
         &(&1 + 1)
       )},
      {"$.objective_tradeoff_report.tradeoffs[0].selected",
       update_in(
         strategy,
         ["objective_tradeoff_report", "tradeoffs", Access.at(0), "selected"],
         &(!&1)
       )},
      {"$.objective_tradeoff_report.tradeoffs[0].rank", reordered}
    ]

    assert row["selected"]

    for {expected_path, invalid} <- invalid_cases do
      produced_errors = assert_produced_errors(invalid)
      assert Enum.any?(produced_errors, &(&1["path"] == expected_path))
    end
  end
end
