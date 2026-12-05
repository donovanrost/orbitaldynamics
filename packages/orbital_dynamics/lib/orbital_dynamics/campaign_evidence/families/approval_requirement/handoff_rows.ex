defmodule OrbitalDynamics.CampaignEvidence.Families.ApprovalRequirement.HandoffRows do
  @moduledoc "The Cadence import manifest row of a approval requirement review row."

  alias OrbitalDynamics.CampaignEvidence.Families.HandoffRows

  alias OrbitalDynamics.CadenceImport.{
    ApprovalContextPolicy,
    CandidateDiffFields,
    JsonNormalization
  }

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    %{
      computed:
        HandoffRows.header("approval_requirement", "review_approval_requirement", "present",
          has_import: false
        ) ++
          [
            {"requirement_type",
             {:first, ["requirement_type", {:from, :source_requirement, "requirement_type"}]}},
            {"required_authority",
             {:first,
              [
                "required_authority",
                {:from, :source_requirement, "required_authority"},
                {:from, :rule_match, "required_authority"},
                {:from, :source_rule_match, "required_authority"},
                {:from, :policy_escalation, "required_authority"}
              ]}},
            {"policy_bundle_id",
             {:first,
              [
                "policy_bundle_id",
                {:from, :source_requirement, "policy_bundle_id"},
                {:from, :policy_decision, "policy_bundle_id"}
              ]}},
            {"rule_id",
             {:first,
              [
                "rule_id",
                {:from, :source_requirement, "rule_id"},
                {:from, :rule_match, "rule_id"},
                {:from, :source_rule_match, "rule_id"},
                {:from, :policy_escalation, "rule_id"}
              ]}},
            {"escalation_level",
             {:first,
              [
                "escalation_level",
                {:from, :rule_match, "escalation_level"},
                {:from, :source_rule_match, "escalation_level"},
                {:from, :policy_escalation, "escalation_level"}
              ]}},
            {"escalation_queue",
             {:first,
              [
                "escalation_queue",
                {:from, :rule_match, "escalation_queue"},
                {:from, :source_rule_match, "escalation_queue"},
                {:from, :policy_escalation, "escalation_queue"}
              ]}},
            {"escalation_role",
             {:first,
              [
                "escalation_role",
                {:from, :rule_match, "escalation_role"},
                {:from, :source_rule_match, "escalation_role"},
                {:from, :policy_escalation, "escalation_role"}
              ]}},
            {"sla_s",
             {:first,
              [
                "sla_s",
                {:from, :rule_match, "sla_s"},
                {:from, :source_rule_match, "sla_s"},
                {:from, :policy_escalation, "sla_s"}
              ]}},
            {"approval_rule_matches",
             {:first,
              ["approval_rule_matches", {:from, :source_requirement, "approval_rule_matches"}]}},
            {"import_activity_context",
             {:call, :normalize_provider_result_artifact_fields,
              [{:call, :generic_review_activity_context, [:row]}]}},
            {"source_policy_escalation",
             {:first, ["source_policy_escalation", {:non_empty, {:bound, :policy_escalation}}]}}
          ],
      passthrough: [
        "subject_id",
        "branch_id",
        "activity_id",
        "activity_type",
        "target_id",
        "required_operator_action",
        "reason",
        "candidate_diff",
        "source_requirement",
        "source_policy_decision"
      ],
      merge: [{:merge_fun, &candidate_diff_fields/1}],
      bind: &bind/1
    }
  end

  defp candidate_diff_fields(%{"candidate_diff" => %{} = diff}) do
    changed_fields = CandidateDiffFields.derive(diff)

    %{
      "invalidated_candidate_id" => diff["invalidated_candidate_id"],
      "invalidated_candidate_ids" => diff["invalidated_candidate_ids"],
      "replacement_candidate_id" => diff["replacement_candidate_id"],
      "invalidated_reason" => diff["invalidated_reason"],
      "semantic_change_reasons" => semantic_change_reasons(diff),
      "semantic_change_details" => diff["semantic_change_details"],
      "changed_fields" => changed_fields,
      "candidate_diff_changed_fields" => changed_fields,
      "candidate_diff_changed_field_count" => CandidateDiffFields.count(changed_fields),
      "candidate_diff_match_status" => diff["candidate_diff_match_status"],
      "candidate_diff_match_count" => diff["candidate_diff_match_count"],
      "semantic_match_status" => diff["semantic_match_status"],
      "semantic_match_candidate_count" => diff["semantic_match_candidate_count"],
      "semantic_match_candidate_ids" => diff["semantic_match_candidate_ids"],
      "candidate_budget_match_status" => diff["candidate_budget_match_status"],
      "candidate_budget_match_count" => diff["candidate_budget_match_count"],
      "budget_dropped_candidate_ids" => diff["budget_dropped_candidate_ids"]
    }
  end

  defp candidate_diff_fields(_row), do: %{}

  defp semantic_change_reasons(candidate_diff) do
    detail_reasons =
      candidate_diff
      |> Map.get("semantic_change_details")
      |> List.wrap()
      |> Enum.filter(&is_map/1)
      |> Enum.map(&Map.get(&1, "reason"))
      |> Enum.filter(&is_binary/1)

    case detail_reasons do
      [] ->
        candidate_diff
        |> Map.get("semantic_change_reasons")
        |> List.wrap()
        |> Enum.filter(&is_binary/1)
        |> Enum.uniq()

      reasons ->
        reasons
    end
  end

  defp bind(row) do
    source_requirement = JsonNormalization.stringify_keys(row["source_requirement"] || %{})
    policy_decision = JsonNormalization.stringify_keys(row["source_policy_decision"] || %{})

    %{
      source_requirement: source_requirement,
      rule_match: ApprovalContextPolicy.first_rule_match(row),
      source_rule_match: ApprovalContextPolicy.first_rule_match(source_requirement),
      policy_decision: policy_decision,
      policy_escalation:
        policy_decision["escalations"]
        |> ApprovalContextPolicy.preferred_escalation(row, source_requirement)
        |> JsonNormalization.stringify_keys()
    }
  end
end
