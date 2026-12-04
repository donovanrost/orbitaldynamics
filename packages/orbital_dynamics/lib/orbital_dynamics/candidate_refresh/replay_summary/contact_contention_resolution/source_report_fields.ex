defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.ContactContentionResolution.SourceReportFields do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.ContactContentionResolution
  alias OrbitalDynamics.CandidateRefresh.SourceReportProjection
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common

  @family "contact_contention_resolution_report"
  @prefix "source_report_contact_contention_resolution_"
  @capacity_pack_prefix "source_report_contact_contention_capacity_pack_"

  # {suffix, operation} reads the summary field named like the suffix. Fields are
  # listed in the order they have always been computed, so malformed input
  # raises the same error as before.
  @resolution_fields [
    {"source_summary_model_counts", :merge_count_maps},
    {"source_summary_schema_contract_counts", :merge_count_maps},
    {"source_artifact_type_counts", :merge_count_maps},
    {"contract", :field},
    {"count", :identity_count},
    {"row_count", :identity_count},
    {"paths", :identity_field},
    {"recommendation_count", :count},
    {"conflict_group_count", :count},
    {"review_recommendation_count", :count},
    {"recommendation_group_ids", :merge_string_lists},
    {"review_group_ids", :merge_string_lists},
    {"ambiguous_group_ids", :merge_string_lists},
    {"ambiguous_duplicate_contact_ids", :merge_string_lists},
    {"ambiguous_duplicate_contact_ids_by_group_id", :merge_string_list_maps},
    {"deferred_contact_count", :count},
    {"status_counts", :merge_count_maps, "resolution_status_counts"},
    {"selection_reason_counts", :merge_count_maps},
    {"selected_contact_ids_by_selection_reason", :merge_string_list_maps},
    {"selected_contact_ids", :merge_string_lists},
    {"selected_contact_ids_by_group_id", :merge_string_list_maps},
    {"deferred_contact_ids", :merge_string_lists},
    {"deferred_contact_ids_by_group_id", :merge_string_list_maps},
    {"review_contact_ids", :merge_string_lists},
    {"review_contact_ids_by_group_id", :merge_string_list_maps},
    {"resource_scope_counts", :merge_count_maps},
    {"selected_contact_ids_by_resource_scope", :merge_string_list_maps},
    {"deferred_contact_ids_by_resource_scope", :merge_string_list_maps},
    {"review_contact_ids_by_resource_scope", :merge_string_list_maps},
    {"selected_contact_ids_by_ground_station", :merge_string_list_maps},
    {"deferred_contact_ids_by_ground_station", :merge_string_list_maps},
    {"direction_counts", :merge_count_maps},
    {"contact_ids_by_direction", :merge_string_list_maps},
    {"direction_routing", :field},
    {"required_operator_action_counts", :merge_count_maps},
    {"review_contact_ids_by_action", :merge_string_list_maps}
  ]

  # {suffix, operation} reads the summary field `capacity_pack_<suffix>`.
  @capacity_pack_fields [
    {"required_capacity_fraction", :numeric_sum},
    {"selected_required_capacity_fraction", :numeric_sum},
    {"deferred_required_capacity_fraction", :numeric_sum},
    {"required_capacity_fraction_by_ground_station", :merge_numeric_maps},
    {"selected_required_capacity_fraction_by_ground_station", :merge_numeric_maps},
    {"deferred_required_capacity_fraction_by_ground_station", :merge_numeric_maps},
    {"required_capacity_fraction_by_status", :merge_numeric_maps},
    {"required_capacity_fraction_source_counts", :merge_count_maps,
     "required_capacity_fraction_source_counts"},
    {"required_capacity_fraction_contact_ids_by_source", :merge_string_list_maps,
     "required_capacity_fraction_contact_ids_by_source"}
  ]

  # {suffix, replay summary field}
  @pressure_fields [
    {"branch_local_contact_contention_resolution_pressure",
     "branch_local_contact_contention_resolution_pressure"},
    {"branch_local_deferred_contact_pressure", "branch_local_deferred_contact_pressure"},
    {"branch_local_capacity_pack_pressure", "branch_local_capacity_pack_pressure"},
    {"branch_local_action_pressure", "branch_local_contact_contention_resolution_action_pressure"}
  ]

  def source_report_summary_fields(refresh_or_artifact, source_reports) do
    {resolution_summary, summary_source, replay_scope} =
      ContactContentionResolution.replay_input(refresh_or_artifact, fn ->
        Map.get(source_reports, @family, %{})
      end)

    summary =
      ContactContentionResolution.summary(resolution_summary, summary_source, replay_scope)

    source_reports
    |> project(@prefix, "", @resolution_fields)
    |> Map.merge(
      project(source_reports, @capacity_pack_prefix, "capacity_pack_", @capacity_pack_fields)
    )
    |> Map.merge(Map.new(@pressure_fields, &{@prefix <> elem(&1, 0), summary[elem(&1, 1)]}))
    |> Common.compact_map()
  end

  defp project(source_reports, prefix, field_prefix, specs) do
    Map.new(specs, fn
      {suffix, operation} ->
        {prefix <> suffix, value(operation, source_reports, field_prefix <> suffix)}

      {suffix, operation, field} ->
        {prefix <> suffix, value(operation, source_reports, field)}
    end)
  end

  # SourceReportProjection has no numeric map merge.
  defp value(:merge_numeric_maps, source_reports, field) do
    source_reports
    |> Map.take([@family])
    |> Map.values()
    |> Enum.map(&Map.get(&1, field))
    |> Common.merge_numeric_maps()
  end

  defp value(operation, source_reports, field),
    do: SourceReportProjection.value(operation, source_reports, @family, field)
end
