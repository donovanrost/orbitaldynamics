defmodule OrbitalDynamics.CampaignEvidence.Families.ProviderCounteroffer.Provenance do
  @moduledoc """
  The provenance stage of the provider counteroffer family (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`).
  """

  @counts ~w(
    reviewable_count counteroffer_cost_delta_count counteroffer_timing_shift_count
    counteroffer_start_delta_count counteroffer_end_delta_count
    counteroffer_duration_delta_count counteroffer_lock_deadline_count
    review_summary_count import_readiness_summary_count plan_impact_summary_count
  )
  @maps ~w(
    counteroffer_status_counts required_operator_action_counts
    counteroffer_review_status_counts counteroffer_negotiation_state_counts
    import_readiness_status_counts import_classification_counts
    provider_counteroffer_import_status_counts counteroffer_lock_deadline_status_counts
    counteroffer_ids_by_import_status counteroffer_ids_by_required_import_action
    counteroffer_ids_by_lock_deadline_status plan_impact_status_counts
  )
  @lists ~w(
    review_counteroffer_ids no_import_required_counteroffer_ids
    affected_station_calendar_entry_ids affected_provider_entry_ids
    impact_counteroffer_ids timing_shift_counteroffer_ids cost_delta_counteroffer_ids
  )
  @timing_counts ~w(
    counteroffer_timing_shift_count counteroffer_start_delta_count counteroffer_end_delta_count
    counteroffer_duration_delta_count
  )

  @doc "The provenance declaration."
  def declaration do
    %{
      key: "provider_counteroffer_report",
      name: "provider_counteroffer",
      # The old replay named the timeline activity state as the source of a candidate source summary.
      branch_source_key: "timeline_activity_state",
      replay: %{
        contract: "provider_counteroffer_report.v1",
        assumptions: [
          "provider_write",
          "schedule_mutation",
          :import_approval,
          "candidate_selection"
        ],
        steps: [
          {:copy,
           Enum.map(@counts, &{&1, :integer}) ++
             Enum.map(@maps, &{&1, :map}) ++
             Enum.map(@lists, &{&1, :list}) ++
             [
               {"counteroffer_cost_delta_total", :fraction},
               {"earliest_counteroffer_lock_deadline_s", :number}
             ]}
        ],
        flags: [
          {:review,
           [
             {:positive_sum, ["review_summary_count", "reviewable_count"]},
             {:any_nonempty_map,
              ~w(required_operator_action_counts counteroffer_review_status_counts
                 counteroffer_negotiation_state_counts)}
           ]},
          {:cost,
           [
             {:positive, "counteroffer_cost_delta_count"},
             {:nonempty_list, "cost_delta_counteroffer_ids"}
           ]},
          {:timing,
           [{:positive_sum, @timing_counts}, {:nonempty_list, "timing_shift_counteroffer_ids"}]},
          {:lock,
           [
             {:positive, "counteroffer_lock_deadline_count"},
             {:present, "earliest_counteroffer_lock_deadline_s"}
           ]},
          {:import_readiness,
           [
             {:positive, "import_readiness_summary_count"},
             {:any_nonempty_map, ~w(import_readiness_status_counts import_classification_counts
                 provider_counteroffer_import_status_counts counteroffer_ids_by_import_status
                 counteroffer_ids_by_required_import_action)},
             {:nonempty_list, "no_import_required_counteroffer_ids"}
           ]},
          {:plan_impact,
           [
             {:positive, "plan_impact_summary_count"},
             {:nonempty_map, "plan_impact_status_counts"},
             {:any_nonempty_list,
              ~w(affected_station_calendar_entry_ids affected_provider_entry_ids
                 impact_counteroffer_ids)}
           ]},
          {"branch_local_counteroffer_pressure",
           [
             {:flag, :review},
             {:flag, :cost},
             {:flag, :timing},
             {:flag, :lock},
             {:flag, :import_readiness},
             {:flag, :plan_impact},
             {:nonempty_map, "counteroffer_status_counts"}
           ]},
          {"branch_local_counteroffer_review_pressure", [{:flag, :review}]},
          {"branch_local_counteroffer_cost_pressure", [{:flag, :cost}]},
          {"branch_local_counteroffer_timing_pressure", [{:flag, :timing}]},
          {"branch_local_counteroffer_lock_pressure", [{:flag, :lock}]},
          {"branch_local_counteroffer_import_readiness_pressure", [{:flag, :import_readiness}]},
          {"branch_local_plan_impact_pressure", [{:flag, :plan_impact}]}
        ]
      },
      projection: %{
        prefix: "source_report_provider_counteroffer_",
        identity: true,
        flags: [
          "branch_local_counteroffer_pressure",
          {"branch_local_review_pressure", "branch_local_counteroffer_review_pressure"},
          {"branch_local_cost_pressure", "branch_local_counteroffer_cost_pressure"},
          {"branch_local_timing_pressure", "branch_local_counteroffer_timing_pressure"},
          {"branch_local_lock_pressure", "branch_local_counteroffer_lock_pressure"},
          {"branch_local_import_readiness_pressure",
           "branch_local_counteroffer_import_readiness_pressure"},
          "branch_local_plan_impact_pressure"
        ],
        fields: [
          {"reviewable_count", :count},
          {"cost_delta_count", :count, "counteroffer_cost_delta_count"},
          {"cost_delta_total", :numeric_sum, "counteroffer_cost_delta_total"},
          {"timing_shift_count", :count, "counteroffer_timing_shift_count"},
          {"start_delta_count", :count, "counteroffer_start_delta_count"},
          {"end_delta_count", :count, "counteroffer_end_delta_count"},
          {"duration_delta_count", :count, "counteroffer_duration_delta_count"},
          {"lock_deadline_count", :count, "counteroffer_lock_deadline_count"},
          {"earliest_lock_deadline_s", :numeric_min, "earliest_counteroffer_lock_deadline_s"},
          {"status_counts", :merge_count_maps, "counteroffer_status_counts"},
          {"required_operator_action_counts", :merge_count_maps},
          {"review_summary_count", :count},
          {"review_status_counts", :merge_count_maps, "counteroffer_review_status_counts"},
          {"negotiation_state_counts", :merge_count_maps,
           "counteroffer_negotiation_state_counts"},
          {"import_readiness_summary_count", :count},
          {"import_readiness_status_counts", :merge_count_maps},
          {"import_classification_counts", :merge_count_maps},
          {"import_status_counts", :merge_count_maps,
           "provider_counteroffer_import_status_counts"},
          {"lock_deadline_status_counts", :merge_count_maps,
           "counteroffer_lock_deadline_status_counts"},
          {"counteroffer_ids_by_import_status", :merge_string_list_maps},
          {"counteroffer_ids_by_required_import_action", :merge_string_list_maps},
          {"counteroffer_ids_by_lock_deadline_status", :merge_string_list_maps},
          {"review_counteroffer_ids", :merge_string_lists},
          {"no_import_required_counteroffer_ids", :merge_string_lists},
          {"plan_impact_summary_count", :count},
          {"plan_impact_status_counts", :merge_count_maps},
          {"affected_station_calendar_entry_ids", :merge_string_lists},
          {"affected_provider_entry_ids", :merge_string_lists},
          {"impact_counteroffer_ids", :merge_string_lists},
          {"timing_shift_counteroffer_ids", :merge_string_lists},
          {"cost_delta_counteroffer_ids", :merge_string_lists}
        ]
      }
    }
  end
end
