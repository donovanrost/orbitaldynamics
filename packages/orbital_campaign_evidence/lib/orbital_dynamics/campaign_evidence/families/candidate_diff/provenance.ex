defmodule OrbitalDynamics.CampaignEvidence.Families.CandidateDiff.Provenance do
  @moduledoc """
  The provenance stage of the candidate diff family (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`).
  """

  @counts ~w(retained_candidate_count new_candidate_count invalidated_candidate_count)

  @maps ~w(
    diff_reason_counts invalidated_reason_counts semantic_change_reason_counts
    candidate_diff_changed_field_counts candidate_diff_candidate_id_counts
    candidate_diff_ground_station_counts
  )

  @doc "The provenance declaration."
  def declaration do
    %{
      key: "candidate_diff_report",
      name: "candidate_diff",
      replay: %{
        contract: "candidate_diff_report.v1",
        assumptions: ["candidate_selection"],
        steps: [{:copy, Enum.map(@counts, &{&1, :integer}) ++ Enum.map(@maps, &{&1, :map})}],
        flags: [
          {"branch_local_diff_pressure",
           [{:positive_sum, @counts -- ["retained_candidate_count"]}, {:any_nonempty_map, @maps}]},
          {"branch_local_new_candidate_pressure",
           [
             {:positive, "new_candidate_count"},
             {:positive_at, "diff_reason_counts", "not_present_in_prior_candidate_set"}
           ]},
          {"branch_local_invalidated_candidate_pressure",
           [
             {:positive, "invalidated_candidate_count"},
             {:nonempty_map, "invalidated_reason_counts"}
           ]},
          {"branch_local_semantic_change_pressure",
           [
             {:nonempty_map, "semantic_change_reason_counts"},
             {:nonempty_map, "candidate_diff_changed_field_counts"},
             {:positive_at, "diff_reason_counts",
              "present_in_prior_candidate_set_with_semantic_changes"}
           ]}
        ]
      },
      projection: %{
        prefix: "source_report_candidate_diff_",
        identity: true,
        flags: ~w(
          branch_local_diff_pressure branch_local_new_candidate_pressure
          branch_local_invalidated_candidate_pressure branch_local_semantic_change_pressure
        ),
        fields:
          Enum.map(@counts, &{&1, :count}) ++
            [
              {"diff_reason_counts", :merge_count_maps},
              {"invalidated_reason_counts", :merge_count_maps},
              {"semantic_change_reason_counts", :merge_count_maps},
              {"changed_field_counts", :merge_count_maps, "candidate_diff_changed_field_counts"},
              {"candidate_id_counts", :merge_count_maps, "candidate_diff_candidate_id_counts"},
              {"ground_station_counts", :merge_count_maps, "candidate_diff_ground_station_counts"}
            ]
      }
    }
  end
end
