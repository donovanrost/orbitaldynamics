defmodule OrbitalDynamics.CampaignEvidence.Families.CandidateRejection.Summary do
  @moduledoc """
  The summary declaration of the `candidate_rejection_report.v2` reports of a candidate refresh
  (see `Orbital.Lineage.Summary`). `__MODULE__.Report` reads one report and its rows.
  """

  alias __MODULE__.Report

  @doc "The summary declaration."
  def declaration do
    %{
      header: %{
        contract: {:constant, "candidate_rejection_report.v2"},
        trust: {:report, [{:fun, &Report.trust_boundaries/1}]},
        counts: false
      },
      steps: [
        {:fields,
         [{"row_count", :sum_count, &Report.row_count/1}] ++
           for(
             field <- ~w(rejected_count reviewable_count invalid_candidate_input_count),
             do: {field, :sum_count, field}
           ) ++
           [
             {"rejection_reason_counts", :count_maps, &Report.rejection_reason_counts/1},
             {"required_operator_action_counts", :count_maps, &Report.required_action_counts/1},
             {"candidate_rejection_candidate_id_counts", :count_maps,
              &Report.candidate_id_counts/1},
             {"candidate_rejection_ground_station_counts", :count_maps,
              &Report.ground_station_counts/1}
           ]}
      ]
    }
  end
end
