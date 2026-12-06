defmodule Orbital.CampaignEvidence.Families.StationReservation.Summary do
  @moduledoc """
  The summary declaration of the `station_reservation_report.v2` reports of a candidate refresh
  (see `Orbital.Lineage.Summary`). `__MODULE__.Report` reads one report; the calendar contention
  readers are those of `Families.StationCalendar.Summary.ProviderContention`.
  """

  alias __MODULE__.Report
  alias Orbital.CampaignEvidence.Families.StationCalendar
  alias Orbital.CampaignEvidence.Families.StationCalendar.Summary.ProviderContention
  alias Orbital.CampaignEvidence.CandidateRefresh.ValueEncoding

  import Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common,
    only: [numeric_report_count: 2, report_count: 1]

  # Hold identifiers the reports carry as explicit fields: {summary field, merge, report field}.
  @hold_id_fields [
    {"reservation_hold_ids", :strings, "reservation_hold_ids"},
    {"reservation_hold_ids_by_expiration_status", :string_lists,
     "reservation_hold_ids_by_expiration_status"},
    {"reservation_hold_ids_by_status", :string_lists, "reservation_hold_ids_by_status"},
    {"reservation_hold_ids_by_reserved_by", :string_lists, "reservation_hold_ids_by_reserved_by"},
    {"reservation_hold_ids_by_row_type", :string_lists, "reservation_hold_ids_by_row_type"},
    {"reservation_hold_contact_ids_by_expiration_status", :string_lists,
     "reservation_hold_contact_ids_by_expiration_status"},
    {"reservation_hold_review_contact_ids", :strings, "review_contact_ids"},
    {"reservation_hold_status_counts", :count_maps, "reservation_hold_status_counts"},
    {"reservation_hold_expiration_status_counts", :count_maps,
     "reservation_hold_expiration_status_counts"}
  ]

  # Counts a report may leave out: {summary field, report field}; `nil` when no report has it.
  @optional_counts [
    {"reservation_hold_count", "reservation_hold_count"},
    {"affected_contact_reservation_hold_count", "affected_contact_reservation_hold_count"},
    {"provider_calendar_contention_hold_count", "provider_calendar_contention_hold_count"},
    {"reservation_hold_expiration_count", "reservation_hold_expiration_count"},
    {"reservation_hold_ready_for_import_count", "ready_for_import_count"},
    {"reservation_hold_review_required_before_import_count",
     "review_required_before_import_count"},
    {"reservation_hold_no_import_required_count", "no_import_required_count"}
  ]

  # Hold import values: {summary field, merge}, read by `Report.hold_import_value/2`.
  @hold_import_values [
    {"reservation_hold_import_status_counts", :count_maps},
    {"required_import_action_counts", :count_maps},
    {"reservation_hold_ids_by_import_status", :string_lists},
    {"reservation_hold_ids_by_required_import_action", :string_lists},
    {"reservation_hold_contact_ids_by_import_status", :string_lists}
  ]

  @doc "The summary declaration."
  def declaration do
    %{
      header: %{
        contract: {:constant, "station_reservation_report.v2"},
        trust:
          {:report,
           [
             {:fun,
              &Orbital.CampaignEvidence.Families.StationCalendar.Summary.row_trust_boundaries/1}
           ]}
      },
      steps: [
        {:fields,
         [
           {"row_count", :sum_count, &Report.row_count/1},
           {"reservation_review_count", :sum_count, &Report.review_count/1},
           {"reservation_hold_review_status_counts", :count_maps,
            {:token, "reservation_hold_review_status"}},
           {"earliest_reservation_hold_expires_at_s", :min_number,
            &(&1
              |> Map.get("earliest_reservation_hold_expires_at_s")
              |> ValueEncoding.numeric_value())},
           {"reservation_hold_ids_by_direction", :string_lists, &Report.hold_ids_by_direction/1},
           {"reservation_hold_contact_ids_by_direction", :string_lists,
            &Report.hold_contact_ids_by_direction/1},
           {"reservation_hold_import_readiness_status_counts", :count_maps,
            &Report.import_readiness_status_counts/1},
           {"reservation_hold_import_classification_counts", :count_maps,
            &Report.import_classification_counts/1},
           {"provider_calendar_contention_group_count", :sum_count,
            &Report.provider_calendar_contention_group_count/1},
           {"provider_calendar_contention_provider_counts", :count_maps,
            &ProviderContention.provider_counts/1},
           {"provider_calendar_contention_ground_station_counts", :count_maps,
            &ProviderContention.ground_station_counts/1},
           {"provider_calendar_contention_provider_entry_ids_by_provider", :string_lists,
            &ProviderContention.provider_entry_ids_by_provider/1},
           {"provider_calendar_contention_provider_entry_ids_by_ground_station", :string_lists,
            &ProviderContention.provider_entry_ids_by_ground_station/1},
           {"provider_calendar_contention_provider_entry_ids_by_direction", :string_lists,
            &ProviderContention.provider_entry_ids_by_direction/1},
           {"affected_contact_count", :sum_count, &Report.affected_contact_count/1},
           {"station_reservation_evidence_row_count", :sum_count, &Report.evidence_count/1},
           {"station_reservation_expiration_evidence_row_count", :sum_count,
            &Report.expiration_evidence_count/1},
           {"station_reservation_match_status_counts", :count_maps,
            &Report.match_status_counts/1},
           {"reservation_status_counts", :count_maps, &Report.status_counts/1},
           {"contact_ids_by_match_status", :string_lists, &Report.contact_ids_by_match_status/1},
           {"contact_ids_by_status", :string_lists, &Report.contact_ids_by_status/1},
           {"reservation_ids_by_match_status", :string_lists, &Report.ids_by_match_status/1},
           {"reservation_ids_by_status", :string_lists, &Report.ids_by_status/1},
           {"reserved_by_counts", :count_maps, &Report.reserved_by_counts/1},
           {"contact_ids_by_reserved_by", :string_lists, &Report.contact_ids_by_reserved_by/1},
           {"reservation_ids_by_reserved_by", :string_lists, &Report.ids_by_reserved_by/1},
           {"direction_counts", :count_maps, &Report.direction_counts/1},
           {"contact_ids_by_direction", :string_lists, &Report.contact_ids_by_direction/1}
         ] ++
           for({field, kind, source} <- @hold_id_fields, do: {field, kind, source}) ++
           for(
             {field, kind} <- @hold_import_values,
             do: {field, kind, &Report.hold_import_value(&1, field)}
           )},
        {:put, "provider_calendar_contention_group_ids", &ProviderContention.group_ids/1},
        {:put, "provider_calendar_contention_source_entry_ids",
         &ProviderContention.source_entry_ids/1},
        {:put, "provider_calendar_contention_provider_entry_ids",
         &ProviderContention.provider_entry_ids/1},
        {:put, "reservation_expires_at_s", &Report.expires_at_s/1},
        {:put, "affected_contact_ids", &Report.affected_contact_ids/1},
        {:put, "reservation_ids", &Report.ids/1},
        {:merge,
         fn fields ->
           %{
             "earliest_reservation_expires_at_s" =>
               fields["reservation_expires_at_s"] |> List.wrap() |> Enum.min(fn -> nil end)
           }
         end},
        {:routes, "direction_routing",
         [
           {"contact_count", "direction_counts", nil},
           {"contact_ids", {:sorted, "contact_ids_by_direction"}, []},
           {"reservation_hold_ids", {:sorted, "reservation_hold_ids_by_direction"}, []},
           {"reservation_hold_contact_ids",
            {:sorted, "reservation_hold_contact_ids_by_direction"}, []}
         ], []}
      ]
    }
    |> put_optional_counts()
  end

  defp put_optional_counts(declaration) do
    puts =
      for {field, source} <- @optional_counts do
        {:put, field,
         fn reports ->
           if Enum.any?(reports, &Map.has_key?(&1, source)) do
             reports
             |> Enum.map(&numeric_report_count(&1, source))
             |> Enum.sum()
             |> report_count()
           end
         end}
      end

    %{declaration | steps: puts ++ declaration.steps}
  end
end
