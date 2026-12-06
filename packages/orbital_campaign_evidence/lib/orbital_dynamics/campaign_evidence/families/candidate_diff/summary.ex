defmodule OrbitalDynamics.CampaignEvidence.Families.CandidateDiff.Summary do
  @moduledoc """
  The summary declaration of the `candidate_diff_report.v1` reports of a candidate refresh (see
  `Orbital.Lineage.Summary`). `__MODULE__.Report` reads the retained, new and invalidated
  candidate rows of one report.
  """

  alias __MODULE__.Report
  alias Orbital.Lineage.Aggregate
  alias Orbital.Lineage.Summary

  @doc "The summary declaration."
  def declaration do
    %{
      header: %{
        contract: {:constant, "candidate_diff_report.v1"},
        trust: {:report, [{:fun, &row_trust_boundaries/1}]},
        counts: false
      },
      steps: [
        # Only the reports' own trust boundaries decide the status.
        {:put, "trust_boundary_status", &status/1},
        {:fields,
         [{"row_count", :sum_count, &Report.row_count/1}] ++
           for(
             kind <- ~w(retained new invalidated),
             do:
               {"#{kind}_candidate_count", :sum_count,
                &Report.candidate_count(&1, "#{kind}_candidates")}
           ) ++
           [
             {"diff_reason_counts", :count_maps, &Report.value_counts(&1, "diff_reason")},
             {"invalidated_reason_counts", :count_maps,
              &Report.value_counts(&1, "invalidated_reason")},
             {"semantic_change_reason_counts", :count_maps,
              &Report.list_value_counts(&1, "semantic_change_reasons")},
             {"candidate_diff_changed_field_counts", :count_maps,
              &Report.list_value_counts(&1, "candidate_diff_changed_fields")},
             {"candidate_diff_candidate_id_counts", :count_maps,
              fn report -> row_counts(report, &Report.candidate_id/1) end},
             {"candidate_diff_ground_station_counts", :count_maps,
              fn report -> row_counts(report, &Report.ground_station_id/1) end}
           ]}
      ]
    }
  end

  defp status(reports),
    do: if(Summary.trust_boundaries(reports, :report) == [], do: "missing", else: "declared")

  defp row_counts(report, read),
    do: report |> Report.rows() |> Enum.map(read) |> Aggregate.token_frequencies()

  defp row_trust_boundaries(report),
    do: report |> Report.rows() |> Enum.flat_map(&Report.trust_boundaries/1)
end
