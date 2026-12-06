defmodule OrbitalDynamics.CampaignEvidence.Families.CandidateRejection.Provenance do
  @moduledoc """
  The provenance stage of the candidate rejection family (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`).
  """

  @counts ~w(rejected_count reviewable_count invalid_candidate_input_count)

  @maps ~w(
    rejection_reason_counts required_operator_action_counts
    candidate_rejection_candidate_id_counts candidate_rejection_ground_station_counts
  )

  @doc "The provenance declaration."
  def declaration do
    %{
      key: "candidate_rejection_report",
      name: "candidate_rejection",
      replay: %{
        contract: "candidate_rejection_report.v2",
        assumptions: ["candidate_selection", :import_approval],
        steps: [{:copy, Enum.map(@counts, &{&1, :integer}) ++ Enum.map(@maps, &{&1, :map})}],
        flags: [
          {"branch_local_rejection_pressure",
           [{:positive_sum, @counts}, {:any_nonempty_map, @maps}]},
          {"branch_local_review_pressure",
           [{:positive, "reviewable_count"}, {:nonempty_map, "required_operator_action_counts"}]},
          {"branch_local_invalid_input_pressure",
           [
             {:positive, "invalid_candidate_input_count"},
             {:positive_at, "rejection_reason_counts", "invalid_candidate_input"}
           ]}
        ]
      },
      projection: %{
        prefix: "source_report_candidate_rejection_",
        identity: true,
        flags: ~w(
          branch_local_rejection_pressure branch_local_review_pressure
          branch_local_invalid_input_pressure
        ),
        fields:
          Enum.map(@counts, &{&1, :count}) ++
            [
              {"rejection_reason_counts", :merge_count_maps},
              {"required_operator_action_counts", :merge_count_maps},
              {"candidate_id_counts", :merge_count_maps,
               "candidate_rejection_candidate_id_counts"},
              {"ground_station_counts", :merge_count_maps,
               "candidate_rejection_ground_station_counts"}
            ]
      }
    }
  end
end
