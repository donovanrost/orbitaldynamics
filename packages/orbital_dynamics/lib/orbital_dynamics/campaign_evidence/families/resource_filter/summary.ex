defmodule OrbitalDynamics.CampaignEvidence.Families.ResourceFilter.Summary do
  @moduledoc """
  The summary declaration of the `resource_filter_report.v1` reports of a candidate refresh (see
  `Orbital.Lineage.Summary`). `__MODULE__.Report` reads the suppressed candidates of one report.
  """

  alias __MODULE__.Report

  @candidate_counts [
    {"suppressed_reason_counts", &Report.suppressed_reason_counts/1},
    {"resource_filter_spacecraft_counts", &Report.spacecraft_counts/1},
    {"resource_filter_resource_counts", &Report.resource_counts/1},
    {"resource_filter_blocking_dimension_counts", &Report.blocking_dimension_counts/1}
  ]

  @candidate_ids [
    {"candidate_ids_by_suppressed_reason", &Report.candidate_ids_by_suppressed_reason/1},
    {"candidate_ids_by_spacecraft", &Report.candidate_ids_by_spacecraft/1},
    {"candidate_ids_by_resource", &Report.candidate_ids_by_resource/1},
    {"candidate_ids_by_blocking_dimension", &Report.candidate_ids_by_blocking_dimension/1}
  ]

  @doc "The summary declaration."
  def declaration do
    %{
      header: %{
        contract: {:derived, "resource_filter_report.v1"},
        trust: %{row: [], report: [{:fun, &Report.trust_boundaries/1}]}
      },
      steps: [
        {:fields,
         [
           {"row_count", :sum_count, &Report.row_count/1},
           {"suppressed_candidate_count", :sum_count, &Report.suppressed_candidate_count/1},
           {"invalid_resource_summary_input_count", :sum_count,
            &Report.invalid_resource_summary_input_count/1},
           {"invalid_resource_summary_input_ids", :strings,
            &Report.invalid_resource_summary_input_ids/1},
           {"direction_counts", :count_maps, &Report.direction_counts/1},
           {"candidate_ids_by_direction", :string_lists, &Report.candidate_ids_by_direction/1}
         ] ++
           for({field, fun} <- @candidate_counts, do: {field, :count_maps, fun}) ++
           for({field, fun} <- @candidate_ids, do: {field, :string_lists, fun})},
        {:routes, "direction_routing",
         [
           {"candidate_count", "direction_counts", nil},
           {"candidate_ids", {:sorted, "candidate_ids_by_direction"}, []}
         ], directions: "directions"}
      ]
    }
  end
end
