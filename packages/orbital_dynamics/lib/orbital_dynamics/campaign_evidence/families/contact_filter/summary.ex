defmodule OrbitalDynamics.CampaignEvidence.Families.ContactFilter.Summary do
  @moduledoc """
  The summary declaration of the `contact_filter_report.v1` reports of a candidate refresh (see
  `Orbital.Lineage.Summary`). `__MODULE__.Report` reads the suppressed candidates of one report.
  """

  alias __MODULE__.Report

  @doc "The summary declaration."
  def declaration do
    groupings = Report.station_groupings()

    %{
      header: %{
        contract: {:constant, "contact_filter_report.v1"},
        trust: %{row: [], report: [{:fun, &trust_boundaries/1}]},
        counts: false
      },
      steps: [
        {:fields,
         [
           {"row_count", :sum_count, &Report.row_count/1},
           {"suppressed_candidate_count", :sum_count, &Report.suppressed_candidate_count/1},
           {"invalid_contact_input_count", :sum_count, &Report.invalid_contact_input_count/1},
           {"invalid_contact_input_ids", :strings, &Report.invalid_contact_input_ids/1},
           {"suppressed_reason_counts", :count_maps, &Report.suppressed_reason_counts/1},
           {"contact_ids_by_suppressed_reason", :string_lists,
            &Report.contact_ids_by_suppressed_reason/1},
           {"direction_counts", :count_maps, &Report.direction_counts/1},
           {"contact_ids_by_direction", :string_lists, &Report.contact_ids_by_direction/1},
           {"station_suppression_count", :sum_count, &Report.station_suppression_count/1}
         ] ++
           for(
             {name, grouping} <- groupings,
             do:
               {"station_suppression_#{name}_counts", :count_maps,
                &Report.station_suppression_counts(&1, grouping)}
           ) ++
           for(
             {identifier_name, identifier} <- Report.station_identifiers(),
             {name, grouping} <- groupings,
             do:
               {"station_suppression_#{identifier_name}_by_#{name}", :string_lists,
                &Report.station_suppression_ids(&1, grouping, identifier)}
           )},
        {:routes, "direction_routing",
         [
           {"contact_count", "direction_counts", nil},
           {"contact_ids", {:sorted, "contact_ids_by_direction"}, []}
         ], directions: "directions"}
      ]
    }
  end

  defp trust_boundaries(%{"suppressed_candidates" => rows} = report) when is_list(rows) do
    Enum.flat_map(rows, &row_trust_boundaries/1) ++
      [report["trust_boundary"], get_in(report, ["provenance", "trust_boundary"])]
  end

  defp trust_boundaries(_report), do: []

  defp row_trust_boundaries(row) do
    [
      row["trust_boundary"] || row["station_calendar_trust_boundary"] ||
        get_in(row, ["provenance", "trust_boundary"]) ||
        get_in(row, ["source_station_calendar_entry", "provenance", "trust_boundary"]),
      row["source_trust_boundary"],
      get_in(row, ["source_contact_suppression", "trust_boundary"]),
      get_in(row, ["source_contact_suppression", "provenance", "trust_boundary"]),
      get_in(row, ["source_station_calendar_entry", "provenance", "trust_boundary"])
    ]
  end
end
