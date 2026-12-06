defmodule OrbitalDynamics.CampaignEvidence.Families.ContactFilter.Provenance do
  @moduledoc """
  The provenance stage of the contact filter family (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`).
  """

  @counts ~w(suppressed_candidate_count invalid_contact_input_count station_suppression_count)
  @station_ids ~w(contact_ids station_calendar_entry_ids station_calendar_provider_entry_ids station_reservation_ids)
  @groupings ~w(ground_station availability status)
  @station_id_maps for ids <- @station_ids,
                       grouping <- @groupings,
                       do: "station_suppression_#{ids}_by_#{grouping}"
  @station_maps Enum.map(@groupings, &"station_suppression_#{&1}_counts") ++ @station_id_maps
  @candidate_maps ~w(suppressed_reason_counts contact_ids_by_suppressed_reason direction_counts)
  @direction_maps ~w(contact_ids_by_direction direction_routing)

  @doc "The provenance declaration."
  def declaration do
    %{
      key: "contact_filter_report",
      name: "contact_filter",
      replay: %{
        contract: "contact_filter_report.v2",
        assumptions: ["contact_allocation", "candidate_selection", :import_approval],
        steps: [
          {:copy,
           Enum.map(@counts, &{&1, :integer}) ++
             Enum.map(@candidate_maps ++ @direction_maps ++ @station_maps, &{&1, :map}) ++
             [{"invalid_contact_input_ids", :value}, {"directions", :list}]}
        ],
        flags: [
          {:candidate_suppression,
           [
             {:positive, "suppressed_candidate_count"},
             {:any_nonempty_map, @candidate_maps ++ @direction_maps},
             {:nonempty_list, "directions"}
           ]},
          {:invalid_input,
           [
             {:positive, "invalid_contact_input_count"},
             {:nonempty_list, "invalid_contact_input_ids"}
           ]},
          {:station_suppression,
           [{:positive, "station_suppression_count"}, {:any_nonempty_map, @station_maps}]},
          {"branch_local_contact_filter_pressure",
           [
             {:flag, :candidate_suppression},
             {:flag, :invalid_input},
             {:flag, :station_suppression}
           ]},
          {"branch_local_candidate_suppression_pressure", [{:flag, :candidate_suppression}]},
          {"branch_local_invalid_contact_input_pressure", [{:flag, :invalid_input}]},
          {"branch_local_station_suppression_pressure", [{:flag, :station_suppression}]}
        ]
      },
      projection: %{
        prefix: "source_report_contact_filter_",
        identity: true,
        flags: ~w(
          branch_local_contact_filter_pressure branch_local_candidate_suppression_pressure
          branch_local_invalid_contact_input_pressure branch_local_station_suppression_pressure
        ),
        fields:
          [
            {"suppressed_candidate_count", :count},
            {"invalid_contact_input_count", :count},
            {"invalid_contact_input_ids", :merge_string_lists},
            {"suppressed_reason_counts", :merge_count_maps},
            {"contact_ids_by_suppressed_reason", :merge_string_list_maps},
            {"direction_counts", :merge_count_maps},
            {"directions", :field},
            {"contact_ids_by_direction", :merge_string_list_maps},
            {"direction_routing", :field},
            {"station_suppression_count", :count}
          ] ++
            Enum.map(@groupings, &{"station_suppression_#{&1}_counts", :merge_count_maps}) ++
            Enum.map(@station_id_maps, &{&1, :merge_string_list_maps})
      }
    }
  end
end
