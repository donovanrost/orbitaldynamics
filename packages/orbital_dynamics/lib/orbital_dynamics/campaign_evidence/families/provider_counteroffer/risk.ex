defmodule OrbitalDynamics.CampaignEvidence.Families.ProviderCounteroffer.Risk do
  @moduledoc """
  The risk of a provider_counteroffer provenance summary: provider counteroffer pressure.
  """

  @copied ~w(
    affected_provider_entry_ids affected_station_calendar_entry_ids
    branch_local_counteroffer_cost_pressure
    branch_local_counteroffer_import_readiness_pressure
    branch_local_counteroffer_lock_pressure branch_local_counteroffer_review_pressure
    branch_local_counteroffer_timing_pressure branch_local_plan_impact_pressure
    cost_delta_counteroffer_ids counteroffer_cost_delta_count
    counteroffer_cost_delta_total counteroffer_duration_delta_count
    counteroffer_end_delta_count counteroffer_ids_by_import_status
    counteroffer_ids_by_lock_deadline_status counteroffer_ids_by_required_import_action
    counteroffer_lock_deadline_count counteroffer_lock_deadline_status_counts
    counteroffer_negotiation_state_counts counteroffer_review_status_counts
    counteroffer_start_delta_count counteroffer_status_counts
    counteroffer_timing_shift_count earliest_counteroffer_lock_deadline_s
    impact_counteroffer_ids import_classification_counts import_readiness_status_counts
    import_readiness_summary_count no_import_required_counteroffer_ids
    plan_impact_status_counts plan_impact_summary_count
    provider_counteroffer_import_status_counts required_operator_action_counts
    review_counteroffer_ids review_summary_count reviewable_count source_report_count
    source_report_paths source_report_row_count timing_shift_counteroffer_ids
    trust_boundaries
  )

  @doc "The risk declaration (see `Orbital.Lineage.Risk`)."
  def declaration do
    %{
      gate: [
        [{true, "branch_local_counteroffer_pressure"}],
        [
          {true, "branch_local_counteroffer_review_pressure"},
          {true, "branch_local_counteroffer_cost_pressure"},
          {true, "branch_local_counteroffer_timing_pressure"},
          {true, "branch_local_counteroffer_lock_pressure"},
          {true, "branch_local_counteroffer_import_readiness_pressure"},
          {true, "branch_local_plan_impact_pressure"}
        ]
      ],
      suppressed_by: {:ref, :provider_counteroffer},
      rows: [
        %{
          name: :provider_counteroffer,
          copy: @copied,
          fields: %{
            "counteroffer_ids" =>
              {:union,
               [
                 {:copy, "review_counteroffer_ids"},
                 {:copy, "impact_counteroffer_ids"},
                 {:copy, "timing_shift_counteroffer_ids"},
                 {:copy, "cost_delta_counteroffer_ids"},
                 {:values, "counteroffer_ids_by_import_status"},
                 {:values, "counteroffer_ids_by_required_import_action"},
                 {:values, "counteroffer_ids_by_lock_deadline_status"}
               ]},
            "feedback_scope" => {:const, "provider_counteroffer"},
            "feedback_source" =>
              {:const, "candidate_source.provider_counteroffer_replay_summary"},
            "reason" =>
              {:const,
               "candidate source provider-counteroffer replay reports review, cost, timing, lock, import-readiness, or plan-impact pressure"},
            "severity" => {:const, "medium"},
            "type" => {:const, "provider_counteroffer_review"}
          }
        }
      ]
    }
  end
end
