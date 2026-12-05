defmodule OrbitalDynamics.CampaignEvidence.Families.CandidateDiff.HandoffRows do
  @moduledoc "The Cadence import manifest row of a candidate diff review row."

  alias OrbitalDynamics.CampaignEvidence.Families.HandoffRows
  alias OrbitalDynamics.CadenceImport.CandidateDiffFields

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    %{
      computed:
        HandoffRows.header("candidate_diff", "review_candidate_diff", "present",
          has_import: false
        ) ++
          [
            {"refresh_gate", {:const, "candidate_diff"}},
            {"refresh_gate_status", {:fun, &gate_status/1}},
            {"candidate_diff_reason_count", {:map, &length/1, {:bound, :reasons}}},
            {"semantic_change_reasons", {:bound, :reasons}},
            {"changed_fields", {:bound, :changed_fields}},
            {"candidate_diff_changed_fields", {:bound, :changed_fields}},
            {"candidate_diff_changed_field_count",
             {:map, &CandidateDiffFields.count/1, {:bound, :changed_fields}}}
          ],
      passthrough: [
        "subject_id",
        "branch_id",
        "activity_id",
        "activity_type",
        "scenario_id",
        "target_id",
        "source_target_id",
        "source_target",
        "target_latitude_deg",
        "target_longitude_deg",
        "target_minimum_elevation_deg",
        "target_priority",
        "target_priority_source",
        "target_priority_objective_ids",
        "target_priority_objective_type",
        "ground_station_id",
        "direction",
        "source_window_id",
        "source_window_type",
        "source_window",
        "source_window_lineage",
        "replacement_source_window_id",
        "replacement_source_window_type",
        "replacement_source_window",
        "replacement_source_window_lineage",
        "starts_at_s",
        "ends_at_s",
        "reason",
        "required_operator_action",
        "candidate_diff",
        "invalidated_candidate_id",
        "invalidated_candidate_ids",
        "replacement_candidate_id",
        "invalidated_reason",
        "semantic_change_details",
        "candidate_diff_match_status",
        "candidate_diff_match_count",
        "semantic_match_status",
        "semantic_match_candidate_count",
        "semantic_match_candidate_ids",
        "candidate_budget_match_status",
        "candidate_budget_match_count",
        "budget_dropped_candidate_ids",
        "invalid_prior_candidate_input",
        "invalid_prior_candidate_input_reason",
        "source_candidate",
        "source_candidate_diff",
        "target_ids",
        "collection_id",
        "collection_ids",
        "product_id",
        "product_ids",
        "payload_id",
        "payload_ids",
        "instrument_id",
        "instrument_ids",
        "objective_id",
        "objective_ids",
        "objective_type",
        "objective_types",
        "objective_status",
        "objective_statuses",
        "source_objective_status",
        "source_objective_statuses",
        "latency_objective",
        "max_latency_s",
        "planned_latency_s",
        "required_contacts",
        "planned_contacts",
        "required_downlink_mb",
        "planned_downlink_mb",
        "contact_result",
        "contact_results",
        "realized_status",
        "realized_statuses",
        "source_activity_id",
        "source_activity_ids",
        "missed_downlink_activity_id",
        "missed_downlink_activity_ids",
        "feedback_source",
        "feedback_sources",
        "feedback_scope",
        "feedback_scopes",
        "trust_boundary",
        "trust_boundaries",
        "derivation_reasons",
        "candidate_downlink_mb",
        "downlink_completion_ratio",
        "selected_downlink_shortfall_mb",
        "downlink_requirement_status",
        "downlink_completion_source",
        "downlink_completion_sources"
      ],
      bind: &bind/1
    }
  end

  defp bind(row) do
    %{reasons: semantic_change_reasons(row), changed_fields: CandidateDiffFields.derive(row)}
  end

  defp gate_status(row) do
    row["candidate_diff_match_status"] ||
      row["semantic_match_status"] ||
      row["candidate_budget_match_status"] ||
      row["invalidated_reason"] ||
      get_in(row, ["candidate_diff", "diff_reason"]) ||
      "candidate_invalidated"
  end

  defp semantic_change_reasons(row) do
    detail_reasons = semantic_change_detail_reasons(row["semantic_change_details"])

    case detail_reasons do
      [] ->
        row
        |> Map.get("semantic_change_reasons")
        |> List.wrap()
        |> Enum.filter(&is_binary/1)
        |> Enum.uniq()

      reasons ->
        reasons
    end
  end

  defp semantic_change_detail_reasons(details) do
    details
    |> List.wrap()
    |> Enum.map(&Map.get(&1, "reason"))
    |> Enum.filter(&is_binary/1)
  end
end
