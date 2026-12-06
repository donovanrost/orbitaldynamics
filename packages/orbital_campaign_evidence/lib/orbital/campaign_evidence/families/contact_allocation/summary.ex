defmodule Orbital.CampaignEvidence.Families.ContactAllocation.Summary do
  @moduledoc false
  # Summarizes the `contact_allocation_report.v2` inputs of a candidate refresh, and
  # turns contact allocation summary artifacts back into reports that can be
  # summarized the same way.
  #
  # Report values are read by `Report` (allocation rows) and one reader per sub-report
  # (capacity pack, station pressure, reservation conflict, station reservation and
  # provider reservation request), merged across reports per field, then correlated
  # so that counts, contact ids and routes agree.

  alias __MODULE__.{
    BlockedInputIdentityCorrelation,
    CapacityPackReport,
    CountMapCorrelation,
    DirectionRouting,
    OutcomeIdentityCorrelation,
    ProviderReservationReport,
    ReasonIdentityCorrelation,
    Report,
    ReservationConflictCorrelation,
    ReservationConflictReport,
    ResourceBlockingCorrelation,
    ReviewIdentityCorrelation,
    RowCountCorrelation,
    StationPressureReport,
    StationPressureReviewCorrelation,
    StationPressureRoutingCorrelation,
    StationReservationReport
  }

  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.EncodedValue
  alias Orbital.CampaignEvidence.CandidateRefresh.ValueEncoding
  alias Orbital.Contacts.ContactPlanning.ContactAllocation, as: CommunicationsContactAllocation

  import Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common,
    only: [
      compact_map: 1,
      merge_nested_string_list_maps: 1,
      numeric_report_count: 2,
      sorted_string_values: 1
    ]

  # Summary fields are declared as {field, merge kind across reports, report reader}, see
  # Orbital.Lineage.Aggregate; the groups are applied in the order of `declaration/0`.

  @station_reservation_fields [
    {"station_reservation_match_status_counts", :count_maps,
     &StationReservationReport.match_status_counts/1},
    {"station_reservation_status_counts", :count_maps, &StationReservationReport.status_counts/1},
    {"station_reserved_by_counts", :count_maps, &StationReservationReport.reserved_by_counts/1},
    {"station_reservation_ids", :strings, &StationReservationReport.ids/1},
    {"station_reservation_contact_ids_by_match_status", :string_lists,
     &StationReservationReport.contact_ids_by_match_status/1},
    {"station_reservation_ids_by_match_status", :string_lists,
     &StationReservationReport.ids_by_match_status/1},
    {"station_reservation_contact_ids_by_status", :string_lists,
     &StationReservationReport.contact_ids_by_status/1},
    {"station_reservation_contact_ids_by_reserved_by", :string_lists,
     &StationReservationReport.contact_ids_by_reserved_by/1},
    {"station_reservation_ids_by_status", :string_lists,
     &StationReservationReport.ids_by_status/1},
    {"station_reservation_ids_by_reserved_by", :string_lists,
     &StationReservationReport.ids_by_reserved_by/1},
    {"station_reservation_expires_at_s", :numbers, &StationReservationReport.expires_at_s/1},
    {"station_reservation_expiration_status_counts", :count_maps,
     &StationReservationReport.expiration_status_counts/1},
    {"station_reservation_contact_ids_by_expiration_status", :string_lists,
     &StationReservationReport.contact_ids_by_expiration_status/1},
    {"station_reservation_ids_by_expiration_status", :string_lists,
     &StationReservationReport.ids_by_expiration_status/1},
    {"station_reservation_expiration_now_s", :min_number,
     &StationReservationReport.expiration_now_s/1},
    {"earliest_station_reservation_expires_at_s", :min_number,
     &StationReservationReport.earliest_expires_at_s/1},
    {"station_reservation_active_contact_count", :sum_count,
     &StationReservationReport.active_contact_count/1},
    {"station_reservation_expired_contact_count", :sum_count,
     &StationReservationReport.expired_contact_count/1},
    {"station_reservation_declared_expiration_contact_count", :sum_count,
     &StationReservationReport.declared_expiration_contact_count/1},
    {"station_reservation_missing_expiration_contact_count", :sum_count,
     &StationReservationReport.missing_expiration_contact_count/1}
  ]

  @allocation_fields [
    {"allocation_status_counts", :count_maps, &__MODULE__.positive_status_counts/1},
    {"effective_allocation_status_counts", :count_maps,
     &__MODULE__.positive_effective_status_counts/1},
    {"allocation_reason_counts", :count_maps, &__MODULE__.positive_reason_counts/1},
    {"direction_counts", :count_maps, &Report.direction_counts/1},
    {"resource_blocking_dimension_counts", :count_maps,
     &Report.resource_blocking_dimension_counts/1},
    {"allocated_contact_ids", :strings, &Report.allocated_contact_ids/1},
    {"returned_allocated_contact_ids", :strings, &Report.returned_allocated_contact_ids/1},
    {"deferred_contact_ids", :strings, &Report.deferred_contact_ids/1},
    {"blocked_contact_ids", :strings, &Report.blocked_contact_ids/1},
    {"policy_blocked_contact_ids", :strings, &Report.policy_blocked_contact_ids/1},
    {"invalid_contact_input_ids", :strings, &Report.invalid_contact_input_ids/1},
    {"status_blocked_contact_ids", :strings, &Report.status_blocked_contact_ids/1},
    {"resource_blocked_contact_ids", :strings, &Report.resource_blocked_contact_ids/1},
    {"review_contact_ids", :strings, &Report.review_contact_ids/1},
    {"contact_ids_by_direction", :string_lists, &Report.contact_ids_by_direction/1},
    {"allocated_contact_ids_by_ground_station", :string_lists,
     &Report.allocated_contact_ids_by_station/1},
    {"returned_allocated_contact_ids_by_ground_station", :string_lists,
     &Report.returned_allocated_contact_ids_by_station/1},
    {"deferred_contact_ids_by_ground_station", :string_lists,
     &Report.deferred_contact_ids_by_station/1},
    {"blocked_contact_ids_by_ground_station", :string_lists,
     &Report.blocked_contact_ids_by_station/1},
    {"policy_blocked_contact_ids_by_ground_station", :string_lists,
     &Report.policy_blocked_contact_ids_by_station/1},
    {"resource_blocked_contact_ids_by_blocking_dimension", :string_lists,
     &Report.resource_blocked_contact_ids_by_dimension/1},
    {"resource_blocked_contact_ids_by_spacecraft", :string_lists,
     &Report.resource_blocked_contact_ids_by_spacecraft/1},
    {"contact_ids_by_allocation_reason", :string_lists,
     &Report.contact_ids_by_allocation_reason/1},
    {"row_count", :sum_count, &Report.row_count/1},
    {"blocked_row_count", :sum_count, &Report.blocked_row_count/1},
    {"deferred_row_count", :sum_count, &Report.deferred_row_count/1},
    {"allocated_contact_count", :sum_count, &Report.allocated_contact_count/1},
    {"returned_allocated_contact_count", :sum_count, &Report.returned_allocated_contact_count/1},
    {"deferred_contact_count", :sum_count, &Report.deferred_contact_count/1},
    {"blocked_contact_count", :sum_count, &Report.blocked_contact_count/1},
    {"policy_blocked_allocated_contact_count", :sum_count,
     &Report.policy_blocked_allocated_contact_count/1},
    {"invalid_contact_input_count", :sum_count, &Report.invalid_contact_input_count/1},
    {"duplicate_contact_id_count", :sum_count, &Report.duplicate_contact_id_count/1},
    {"status_blocked_contact_count", :sum_count, &Report.status_blocked_contact_count/1},
    {"resource_blocked_contact_count", :sum_count, &Report.resource_blocked_contact_count/1}
  ]

  @capacity_pack_fields [
    {"capacity_pack_contact_count", :sum_count, &CapacityPackReport.contact_count/1},
    {"reduced_capacity_pack_group_count", :sum_count, &CapacityPackReport.reduced_group_count/1},
    {"capacity_pack_status_counts", :count_maps, &CapacityPackReport.status_counts/1},
    {"capacity_pack_contact_status_counts", :count_maps,
     &CapacityPackReport.contact_status_counts/1},
    {"reduced_capacity_pack_status_counts", :count_maps,
     &CapacityPackReport.reduced_status_counts/1},
    {"capacity_pack_group_ids", :strings, &CapacityPackReport.group_ids/1},
    {"reduced_capacity_packed_contact_ids", :strings, &CapacityPackReport.packed_contact_ids/1},
    {"reduced_capacity_deferred_contact_ids", :strings,
     &CapacityPackReport.deferred_contact_ids/1},
    {"capacity_pack_contact_ids_by_ground_station", :string_lists,
     &CapacityPackReport.contact_ids_by_station/1},
    {"capacity_pack_contact_ids_by_direction", :string_lists,
     &CapacityPackReport.contact_ids_by_direction/1},
    {"capacity_pack_contact_ids_by_status", :string_lists,
     &CapacityPackReport.contact_ids_by_status/1},
    {"capacity_pack_group_ids_by_status", :string_lists,
     &CapacityPackReport.group_ids_by_status/1},
    {"capacity_pack_selected_contact_ids_by_ground_station", :string_lists,
     &CapacityPackReport.selected_contact_ids_by_station/1},
    {"capacity_pack_selected_contact_ids_by_direction", :string_lists,
     &CapacityPackReport.selected_contact_ids_by_direction/1},
    {"capacity_pack_deferred_contact_ids_by_ground_station", :string_lists,
     &CapacityPackReport.deferred_contact_ids_by_station/1},
    {"capacity_pack_deferred_contact_ids_by_direction", :string_lists,
     &CapacityPackReport.deferred_contact_ids_by_direction/1},
    {"required_capacity_fraction_source_counts", :count_maps,
     &CapacityPackReport.required_capacity_source_counts/1},
    {"required_capacity_fraction_contact_ids_by_source", :string_lists,
     &CapacityPackReport.required_capacity_contact_ids_by_source/1},
    {"capacity_pack_required_capacity_fraction", :sum_number,
     &CapacityPackReport.required_fraction/1},
    {"capacity_pack_selected_required_capacity_fraction", :sum_number,
     &CapacityPackReport.selected_required_fraction/1},
    {"capacity_pack_deferred_required_capacity_fraction", :sum_number,
     &CapacityPackReport.deferred_required_fraction/1},
    {"capacity_pack_required_capacity_fraction_by_status", :numeric_maps,
     &CapacityPackReport.required_fraction_by_status/1},
    {"capacity_pack_required_capacity_fraction_by_ground_station", :numeric_maps,
     &CapacityPackReport.required_fraction_by_station/1},
    {"capacity_pack_required_capacity_fraction_by_direction", :numeric_maps,
     &CapacityPackReport.required_fraction_by_direction/1},
    {"capacity_pack_selected_required_capacity_fraction_by_ground_station", :numeric_maps,
     &CapacityPackReport.selected_required_fraction_by_station/1},
    {"capacity_pack_selected_required_capacity_fraction_by_direction", :numeric_maps,
     &CapacityPackReport.selected_required_fraction_by_direction/1},
    {"capacity_pack_deferred_required_capacity_fraction_by_ground_station", :numeric_maps,
     &CapacityPackReport.deferred_required_fraction_by_station/1},
    {"capacity_pack_deferred_required_capacity_fraction_by_direction", :numeric_maps,
     &CapacityPackReport.deferred_required_fraction_by_direction/1}
  ]

  @station_pressure_fields [
    {"station_pressure_contact_count", :sum_count, &StationPressureReport.contact_count/1},
    {"station_pressure_review_contact_count", :sum_count,
     &StationPressureReport.review_contact_count/1},
    {"station_pressure_ground_station_counts", :count_maps,
     &StationPressureReport.ground_station_counts/1},
    {"station_pressure_availability_counts", :count_maps,
     &StationPressureReport.availability_counts/1},
    {"station_pressure_precedence_availability_counts", :count_maps,
     &StationPressureReport.precedence_availability_counts/1},
    {"station_pressure_precedence_rank_counts", :count_maps,
     &StationPressureReport.precedence_rank_counts/1},
    {"station_pressure_status_counts", :count_maps, &StationPressureReport.status_counts/1},
    {"station_pressure_direction_counts", :count_maps, &StationPressureReport.direction_counts/1},
    {"station_pressure_contact_ids", :strings, &StationPressureReport.contact_ids/1},
    {"station_pressure_review_contact_ids", :strings,
     &StationPressureReport.review_contact_ids/1},
    {"station_pressure_contact_ids_by_ground_station", :string_lists,
     &StationPressureReport.contact_ids_by_ground_station/1},
    {"station_pressure_contact_ids_by_availability", :string_lists,
     &StationPressureReport.contact_ids_by_availability/1},
    {"station_pressure_contact_ids_by_precedence_availability", :string_lists,
     &StationPressureReport.contact_ids_by_precedence_availability/1},
    {"station_pressure_contact_ids_by_precedence_rank", :string_lists,
     &StationPressureReport.contact_ids_by_precedence_rank/1},
    {"station_pressure_contact_ids_by_status", :string_lists,
     &StationPressureReport.contact_ids_by_status/1},
    {"station_pressure_contact_ids_by_direction", :string_lists,
     &StationPressureReport.contact_ids_by_direction/1},
    {"station_pressure_contact_ids_by_direction_and_ground_station", :nested_string_lists,
     &StationPressureReport.contact_ids_by_direction_and_station/1}
  ]

  @reservation_conflict_fields [
    {"reservation_conflict_contact_count", :sum_count,
     &ReservationConflictReport.contact_count/1},
    {"reservation_conflict_match_status_counts", :count_maps,
     &ReservationConflictReport.match_status_counts/1},
    {"reservation_conflict_direction_counts", :count_maps,
     &ReservationConflictReport.direction_counts/1},
    {"reservation_conflict_contact_ids", :strings, &ReservationConflictReport.contact_ids/1},
    {"reservation_conflict_contact_ids_by_match_status", :string_lists,
     &ReservationConflictReport.contact_ids_by_match_status/1},
    {"reservation_conflict_reservation_ids_by_match_status", :string_lists,
     &ReservationConflictReport.reservation_ids_by_match_status/1},
    {"reservation_conflict_contact_ids_by_direction", :string_lists,
     &ReservationConflictReport.contact_ids_by_direction/1},
    {"reservation_conflict_contact_ids_by_direction_and_ground_station", :nested_string_lists,
     &ReservationConflictReport.contact_ids_by_direction_and_station/1}
  ]

  @provider_reservation_fields [
    {"provider_reservation_candidate_contact_count", :sum_count,
     &ProviderReservationReport.candidate_contact_count/1},
    {"provider_reservation_request_contact_count", :sum_count,
     &ProviderReservationReport.request_contact_count/1},
    {"provider_reservation_review_contact_count", :sum_count,
     &ProviderReservationReport.review_contact_count/1},
    {"provider_reservation_no_request_contact_count", :sum_count,
     &ProviderReservationReport.no_request_contact_count/1},
    {"provider_reservation_request_status_counts", :count_maps,
     &ProviderReservationReport.request_status_counts/1},
    {"provider_reservation_request_contact_ids", :strings,
     &ProviderReservationReport.request_contact_ids/1},
    {"provider_reservation_review_contact_ids", :strings,
     &ProviderReservationReport.review_contact_ids/1},
    {"provider_reservation_no_request_contact_ids", :strings,
     &ProviderReservationReport.no_request_contact_ids/1},
    {"provider_reservation_request_contact_ids_by_ground_station", :string_lists,
     &ProviderReservationReport.request_contact_ids_by_station/1},
    {"provider_reservation_review_contact_ids_by_ground_station", :string_lists,
     &ProviderReservationReport.review_contact_ids_by_station/1},
    {"provider_reservation_no_request_contact_ids_by_direction", :string_lists,
     &ProviderReservationReport.no_request_contact_ids_by_direction/1},
    {"provider_reservation_request_contact_ids_by_direction", :string_lists,
     &ProviderReservationReport.request_contact_ids_by_direction/1},
    {"provider_reservation_review_contact_ids_by_direction", :string_lists,
     &ProviderReservationReport.review_contact_ids_by_direction/1},
    {"provider_reservation_no_request_contact_ids_by_direction_and_ground_station",
     :nested_string_lists,
     &ProviderReservationReport.no_request_contact_ids_by_direction_and_station/1},
    {"provider_reservation_request_contact_ids_by_direction_and_ground_station",
     :nested_string_lists,
     &ProviderReservationReport.request_contact_ids_by_direction_and_station/1},
    {"provider_reservation_review_contact_ids_by_direction_and_ground_station",
     :nested_string_lists,
     &ProviderReservationReport.review_contact_ids_by_direction_and_station/1},
    {"provider_reservation_request_contact_ids_by_match_status", :string_lists,
     &ProviderReservationReport.request_contact_ids_by_match_status/1},
    {"provider_reservation_review_contact_ids_by_match_status", :string_lists,
     &ProviderReservationReport.review_contact_ids_by_match_status/1},
    {"provider_reservation_request_ids_by_match_status", :string_lists,
     &ProviderReservationReport.request_ids_by_match_status/1},
    {"provider_reservation_review_ids_by_match_status", :string_lists,
     &ProviderReservationReport.review_ids_by_match_status/1}
  ]

  @source_summary_schema_contracts [
    {"provider_reservation_request_summary_schema_contract",
     "contact_allocation_provider_reservation_request_summary.v2"},
    {"contact_allocation_summary_schema_contract", "contact_allocation_summary.v2"},
    {"station_pressure_summary_schema_contract",
     "contact_allocation_station_pressure_summary.v2"},
    {"reservation_conflict_summary_schema_contract",
     "contact_allocation_reservation_conflict_summary.v2"},
    {"capacity_pack_summary_schema_contract", "contact_allocation_capacity_pack_summary.v2"}
  ]

  # Fields a preserved summary report copies from a summary artifact, as
  # {field, how}: `:value` as-is, `:count` a non-negative count, `:number` numeric,
  # `:strings` a sorted string list, `:ids` a map of sorted string lists.
  @preserved_count_fields [
    {"allocated_contact_count", :count},
    {"returned_allocated_contact_count", :count},
    {"policy_blocked_allocated_contact_count", :count},
    {"deferred_contact_count", :count},
    {"blocked_contact_count", :count},
    {"invalid_contact_input_count", :count},
    {"status_blocked_contact_count", :count},
    {"resource_blocked_contact_count", :count},
    {"duplicate_contact_id_count", :count},
    {"allocation_status_counts", :value},
    {"effective_allocation_status_counts", :value},
    {"allocation_reason_counts", :value}
  ]

  @preserved_contact_fields [
    {"contact_ids_by_allocation_reason", :ids},
    {"allocated_contact_ids", :strings},
    {"allocated_contact_ids_by_ground_station_id", :ids},
    {"returned_allocated_contact_ids", :strings},
    {"returned_allocated_contact_ids_by_ground_station_id", :ids},
    {"deferred_contact_ids", :strings},
    {"deferred_contact_ids_by_ground_station_id", :ids},
    {"blocked_contact_ids", :strings},
    {"blocked_contact_ids_by_ground_station_id", :ids},
    {"policy_blocked_contact_ids", :strings},
    {"policy_blocked_contact_ids_by_ground_station_id", :ids},
    {"review_contact_ids", :strings}
  ]

  @preserved_capacity_pack_fields [
    {"capacity_pack_status_counts", :value},
    {"capacity_pack_contact_count", :count},
    {"capacity_pack_required_capacity_fraction", :number},
    {"capacity_pack_contact_ids_by_status", :ids},
    {"capacity_pack_contact_ids_by_ground_station_id", :ids},
    {"capacity_pack_selected_contact_ids_by_ground_station_id", :ids},
    {"capacity_pack_deferred_contact_ids_by_ground_station_id", :ids},
    {"capacity_pack_contact_ids_by_direction", :ids},
    {"capacity_pack_selected_contact_ids_by_direction", :ids},
    {"capacity_pack_deferred_contact_ids_by_direction", :ids},
    {"capacity_pack_selected_required_capacity_fraction", :number},
    {"capacity_pack_deferred_required_capacity_fraction", :number},
    {"capacity_pack_required_capacity_fraction_by_status", :value},
    {"capacity_pack_required_capacity_fraction_by_ground_station_id", :value},
    {"capacity_pack_selected_required_capacity_fraction_by_ground_station_id", :value},
    {"capacity_pack_deferred_required_capacity_fraction_by_ground_station_id", :value},
    {"capacity_pack_required_capacity_fraction_by_direction", :value},
    {"capacity_pack_selected_required_capacity_fraction_by_direction", :value},
    {"capacity_pack_deferred_required_capacity_fraction_by_direction", :value},
    {"required_capacity_fraction_source_counts", :value},
    {"required_capacity_fraction_contact_ids_by_source", :ids},
    {"reduced_capacity_packed_contact_ids", :strings},
    {"reduced_capacity_deferred_contact_ids", :strings},
    {"reduced_capacity_pack_group_count", :count},
    {"reduced_capacity_pack_status_counts", :value},
    {"capacity_pack_group_ids", :strings},
    {"capacity_pack_group_ids_by_status", :ids}
  ]

  @preserved_reservation_conflict_fields [
    {"reservation_conflict_contact_ids", :strings},
    {"reservation_conflict_match_status_counts", :value},
    {"reservation_conflict_contact_ids_by_match_status", :ids},
    {"reservation_conflict_reservation_ids_by_match_status", :ids},
    {"reservation_conflict_contact_ids_by_direction", :ids}
  ]

  @preserved_station_reservation_fields [
    {"station_reservation_match_status_counts", :value},
    {"station_reservation_status_counts", :value},
    {"station_reserved_by_counts", :value},
    {"station_reservation_ids", :strings},
    {"station_reservation_contact_ids_by_match_status", :ids},
    {"station_reservation_contact_ids_by_status", :ids},
    {"station_reservation_contact_ids_by_reserved_by", :ids},
    {"station_reservation_ids_by_status", :ids},
    {"station_reservation_ids_by_reserved_by", :ids},
    {"station_reservation_expires_at_s", :numbers},
    {"station_reservation_expiration_now_s", :number},
    {"station_reservation_expiration_status_counts", :value},
    {"station_reservation_active_contact_count", :count},
    {"station_reservation_expired_contact_count", :count},
    {"station_reservation_declared_expiration_contact_count", :count},
    {"station_reservation_missing_expiration_contact_count", :count},
    {"earliest_station_reservation_expires_at_s", :number},
    {"station_reservation_contact_ids_by_expiration_status", :ids},
    {"station_reservation_ids_by_expiration_status", :ids}
  ]

  @preserved_station_pressure_fields [
    {"station_pressure_contact_count", :count},
    {"station_pressure_review_contact_count", :count},
    {"station_pressure_contact_ids", :present_strings},
    {"station_pressure_contact_ids_by_ground_station_id", :ids},
    {"station_pressure_contact_ids_by_ground_station", :ids},
    {"station_pressure_contact_ids_by_availability", :ids},
    {"station_pressure_contact_ids_by_precedence_availability", :ids},
    {"station_pressure_contact_ids_by_precedence_rank", :ids},
    {"station_pressure_contact_ids_by_status", :ids},
    {"station_pressure_contact_ids_by_direction", :ids}
  ]

  @preserved_provider_reservation_fields [
    {"provider_reservation_request_contact_ids", :strings},
    {"provider_reservation_review_contact_ids", :strings},
    {"provider_reservation_no_request_contact_ids", :strings},
    {"provider_reservation_request_contact_ids_by_ground_station_id", :ids},
    {"provider_reservation_review_contact_ids_by_ground_station_id", :ids},
    {"provider_reservation_no_request_contact_ids_by_direction", :ids},
    {"provider_reservation_request_contact_ids_by_direction", :ids},
    {"provider_reservation_review_contact_ids_by_direction", :ids}
  ]

  @preserved_provider_reservation_match_status_fields [
    {"provider_reservation_request_contact_ids_by_match_status", :ids},
    {"provider_reservation_review_contact_ids_by_match_status", :ids},
    {"provider_reservation_request_ids_by_match_status", :ids},
    {"provider_reservation_review_ids_by_match_status", :ids}
  ]

  @trust %{
    row: [
      "trust_boundary",
      "resource_trust_boundary",
      ["provenance", "trust_boundary"],
      ["source_contact_allocation", "trust_boundary"],
      ["source_contact_allocation", "provenance", "trust_boundary"],
      ["source_resource_suppression", "resource_trust_boundary"],
      ["source_resource_suppression", "resource_provenance", "trust_boundary"],
      "_source_report_trust_boundary"
    ],
    report: [
      ["trust_boundary"],
      ["provenance", "trust_boundary"],
      ["metadata", "trust_boundary"],
      {:list, ["trust_boundaries"]}
    ]
  }

  @doc false
  def positive_status_counts(report),
    do: report |> Report.status_counts() |> CountMapCorrelation.positive_counts()

  @doc false
  def positive_reason_counts(report),
    do: report |> Report.reason_counts() |> CountMapCorrelation.positive_counts()

  @doc false
  def positive_effective_status_counts(report),
    do: report |> Report.effective_status_counts() |> CountMapCorrelation.positive_counts()

  @doc "The summary declaration (see `Orbital.Lineage.Summary`)."
  def declaration do
    %{
      header: %{
        contract: {:constant, "contact_allocation_report.v2"},
        trust: @trust,
        source_contracts: @source_summary_schema_contracts
      },
      steps: [
        {:put, "direction_routing", &DirectionRouting.fields/1},
        {:fields, @station_reservation_fields},
        {:fields, @allocation_fields},
        {:fields, @capacity_pack_fields},
        {:fields, @station_pressure_fields},
        {:fields, @reservation_conflict_fields},
        {:acc, &StationPressureRoutingCorrelation.fields/1},
        {:acc, &ReservationConflictCorrelation.fields/1},
        {:fields, @provider_reservation_fields},
        {:merge, &DirectionRouting.direction_fields_from_summary/1},
        {:acc, &CountMapCorrelation.fields/1},
        {:acc, &RowCountCorrelation.fields/1},
        {:acc, &OutcomeIdentityCorrelation.fields/1},
        {:acc, &ResourceBlockingCorrelation.fields/1},
        {:acc, &BlockedInputIdentityCorrelation.fields/1},
        {:acc, &ReasonIdentityCorrelation.fields/1},
        {:acc, &ReviewIdentityCorrelation.fields/1},
        {:acc, &StationPressureReviewCorrelation.fields/1}
      ]
    }
  end

  # Summary artifacts as reports

  @summary_models [
    "artifact_only_contact_allocation_summary",
    "artifact_only_contact_allocation_station_pressure_summary",
    "artifact_only_contact_allocation_reservation_conflict_summary",
    "artifact_only_contact_allocation_capacity_pack_summary"
  ]
  @provider_reservation_request_summary_model "artifact_only_contact_allocation_provider_reservation_request_summary"
  @provider_reservation_request_row_keys ~w(rows provider_reservation_request_rows provider_reservation_review_rows)
  @provider_reservation_request_row_fields ~w(provider_reservation_request_rows provider_reservation_review_rows)

  @doc """
  The report a summary artifact is read as, or `nil` when `summary` is not a contact allocation
  summary artifact: the collect stage's rule for summary values.
  """
  def report_from_summary_artifact(%{} = summary) do
    cond do
      Map.get(summary, "model") in @summary_models and is_list(Map.get(summary, "rows")) ->
        report_from_summary(summary)

      provider_reservation_request_summary?(summary) ->
        report_from_provider_reservation_request_summary(summary)

      true ->
        nil
    end
  end

  defp provider_reservation_request_summary?(summary) do
    Map.get(summary, "model") == @provider_reservation_request_summary_model and
      (Enum.any?(@provider_reservation_request_row_keys, &is_list(Map.get(summary, &1))) or
         Enum.any?(Map.keys(summary), fn key ->
           key = to_string(key)

           String.starts_with?(key, "provider_reservation_") and
             key not in @provider_reservation_request_row_fields
         end))
  end

  def report_from_summary(%{} = summary) do
    rows = preserved_rows(summary, "rows")
    review_rows = summary |> review_row_values() |> preserved_rows()

    %{
      "schema_contract" => "contact_allocation_report.v2",
      "model" => "preserved_contact_allocation_summary",
      "source" => Map.get(summary, "source"),
      "source_summary_model" => Map.get(summary, "model"),
      "source_summary_schema_contract" => Map.get(summary, "schema_contract"),
      "source_artifact_type" => Map.get(summary, "source_artifact_type"),
      "rows" => rows,
      "review_rows" => review_rows
    }
    |> Map.merge(%{
      "row_count" => count_or(summary, "input_contact_count", length(rows)),
      "review_row_count" => count_or(summary, "review_row_count", length(review_rows))
    })
    |> Map.merge(preserved_fields(summary, @preserved_count_fields))
    |> Map.merge(preserved_fields(summary, @preserved_contact_fields))
    |> maybe_put("provenance", Map.get(summary, "provenance"))
    |> Map.merge(preserved_fields(summary, @preserved_capacity_pack_fields))
    |> Map.put(
      "reduced_capacity_pack_groups",
      preserved_rows(summary, "reduced_capacity_pack_groups")
    )
    |> Map.merge(preserved_reservation_conflict_fields(summary))
    |> Map.merge(preserved_fields(summary, @preserved_station_reservation_fields))
    |> Map.merge(preserved_station_pressure_fields(summary))
    |> compact_map()
  end

  def report_from_provider_reservation_request_summary(%{} = summary) do
    source_rows = preserved_rows(summary, "rows")
    request_rows = preserved_rows(summary, "provider_reservation_request_rows")
    review_rows = preserved_rows(summary, "provider_reservation_review_rows")
    full_rows? = source_rows != []
    rows = if full_rows?, do: source_rows, else: request_rows ++ review_rows

    # With full rows the request summary is derived again from them.
    {summary_values, request_rows, review_rows} =
      if full_rows? do
        derived =
          CommunicationsContactAllocation.provider_reservation_request_summary(%{
            "schema_contract" => "contact_allocation_report.v2",
            "source" => Map.get(summary, "source"),
            "rows" => rows
          })

        {derived, preserved_rows(derived, "provider_reservation_request_rows"),
         preserved_rows(derived, "provider_reservation_review_rows")}
      else
        {summary, request_rows, review_rows}
      end

    %{
      "schema_contract" => "contact_allocation_report.v2",
      "model" => "preserved_contact_allocation_provider_reservation_request_summary",
      "source" => Map.get(summary, "source"),
      "source_summary_model" => Map.get(summary, "model"),
      "source_summary_schema_contract" => Map.get(summary, "schema_contract"),
      "source_summary_full_rows_present" => full_rows?,
      "source_artifact_type" => Map.get(summary, "source_artifact_type"),
      "rows" => Map.get(summary_values, "rows", rows)
    }
    |> Map.merge(provider_reservation_request_fields(summary_values, request_rows, review_rows))
    |> maybe_put("provenance", Map.get(summary, "provenance"))
    |> compact_map()
  end

  defp provider_reservation_request_fields(%{} = summary, request_rows, review_rows) do
    %{
      "provider_reservation_candidate_contact_count" =>
        count_or(
          summary,
          "provider_reservation_candidate_contact_count",
          length(request_rows) + length(review_rows)
        ),
      "provider_reservation_request_contact_count" =>
        count_or(summary, "provider_reservation_request_contact_count", length(request_rows)),
      "provider_reservation_review_contact_count" =>
        count_or(summary, "provider_reservation_review_contact_count", length(review_rows)),
      "provider_reservation_no_request_contact_count" =>
        numeric_report_count(summary, "provider_reservation_no_request_contact_count"),
      "provider_reservation_request_status" =>
        Map.get(summary, "provider_reservation_request_status")
    }
    |> Map.merge(preserved_fields(summary, @preserved_provider_reservation_fields))
    |> Map.merge(
      Map.new(~w(no_request request review), fn kind ->
        field = "provider_reservation_#{kind}_contact_ids_by_direction_and_ground_station"
        {field <> "_id", nested_id_map_fields(summary, [field <> "_id", field])}
      end)
    )
    |> Map.merge(preserved_fields(summary, @preserved_provider_reservation_match_status_fields))
  end

  defp preserved_reservation_conflict_fields(summary) do
    contact_count = ReservationConflictReport.fallback_contact_count(summary)

    summary
    |> preserved_fields(@preserved_reservation_conflict_fields)
    |> Map.put("reservation_conflict_contact_count", contact_count)
    |> Map.put(
      "reservation_conflict_contact_ids_by_direction_and_ground_station",
      nested_id_map_fields(summary, [
        "reservation_conflict_contact_ids_by_direction_and_ground_station",
        "reservation_conflict_contact_ids_by_direction_and_ground_station_id"
      ])
    )
  end

  defp preserved_station_pressure_fields(summary) do
    review_contact_ids =
      if Map.has_key?(summary, "station_pressure_review_contact_ids") do
        sorted_string_values(Map.get(summary, "station_pressure_review_contact_ids", []))
      end

    %{"station_pressure_review_contact_ids" => review_contact_ids}
    |> Map.merge(preserved_fields(summary, @preserved_station_pressure_fields))
    |> Map.put(
      "station_pressure_contact_ids_by_direction_and_ground_station",
      nested_id_map(summary, "station_pressure_contact_ids_by_direction_and_ground_station") ||
        nested_id_map(summary, "station_pressure_contact_ids_by_direction_and_ground_station_id")
    )
  end

  defp preserved_fields(summary, specs),
    do: Map.new(specs, fn {field, how} -> {field, preserved(how, summary, field)} end)

  defp preserved(:value, summary, field), do: Map.get(summary, field)
  defp preserved(:count, summary, field), do: numeric_report_count(summary, field)

  defp preserved(:number, summary, field),
    do: ValueEncoding.numeric_value(Map.get(summary, field))

  defp preserved(:numbers, summary, field), do: summary |> Map.get(field) |> number_list()
  defp preserved(:strings, summary, field), do: sorted_string_values(Map.get(summary, field, []))
  defp preserved(:ids, summary, field), do: summary |> Map.get(field) |> Report.map_value_lists()

  defp preserved(:present_strings, summary, field) do
    if Map.has_key?(summary, field), do: summary |> Map.get(field) |> sorted_string_values()
  end

  defp preserved_rows(summary, field) do
    summary
    |> Map.get(field, [])
    |> preserved_rows()
  end

  defp preserved_rows(rows) do
    rows
    |> List.wrap()
    |> Enum.filter(&is_map/1)
    |> Enum.map(&EncodedValue.stringify_keys_with_keyword_maps/1)
  end

  defp review_row_values(summary),
    do: Map.get(summary, "review_rows") || Map.get(summary, "reservation_review_rows") || []

  defp nested_id_map(summary, field),
    do: summary |> Map.get(field) |> Report.nested_map_value_lists()

  defp nested_id_map_fields(summary, fields),
    do: fields |> Enum.map(&Map.get(summary, &1)) |> merge_nested_string_list_maps()

  defp count_or(summary, field, fallback_count) do
    case numeric_report_count(summary, field) do
      0 -> fallback_count
      count -> count
    end
  end

  defp maybe_put(map, _key, nil), do: map
  defp maybe_put(map, key, value), do: Map.put(map, key, value)

  # Numbers de-duplicated and sorted (nested lists flattened), nil when none.
  defp number_list(nil), do: nil

  defp number_list(values) when is_list(values) do
    values
    |> List.flatten()
    |> Enum.map(&ValueEncoding.numeric_value/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.sort()
    |> case do
      [] -> nil
      numbers -> numbers
    end
  end

  defp number_list(value), do: number_list([value])
end
