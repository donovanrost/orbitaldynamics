defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.ContactContention.SourceReportFields do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.ContactContention
  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.ContactContention.Summary
  alias OrbitalDynamics.CandidateRefresh.SourceReportProjection

  @family "contact_contention_report"
  @prefix "source_report_contact_contention_"

  @summary_fields [
    {"contract", :field, "contract"},
    {"count", :identity_count, "count"},
    {"row_count", :identity_count, "row_count"},
    {"paths", :identity_field, "paths"},
    {"conflict_group_count", :count, "conflict_group_count"},
    {"invalid_contact_input_count", :count, "invalid_contact_input_count"}
  ]

  # {replay summary field, merge operation}: merged across reports, then correlated
  # by `Summary.correlate/3`.
  @raw_fields [
    {"invalid_contact_input_ids", :merge_string_lists},
    {"required_operator_action_counts", :merge_count_maps},
    {"resource_scope_counts", :merge_count_maps},
    {"contact_contention_ground_station_counts", :merge_count_maps},
    {"contact_contention_contact_id_counts", :merge_count_maps},
    {"direction_counts", :merge_count_maps},
    {"contact_ids_by_direction", :merge_string_list_maps}
  ]

  # {output suffix, correlated field}
  @correlated_fields [
    {"invalid_contact_input_ids", "invalid_contact_input_ids"},
    {"required_operator_action_counts", "required_operator_action_counts"},
    {"resource_scope_counts", "resource_scope_counts"},
    {"ground_station_counts", "contact_contention_ground_station_counts"},
    {"contact_id_counts", "contact_contention_contact_id_counts"},
    {"direction_counts", "direction_counts"},
    {"contact_ids_by_direction", "contact_ids_by_direction"},
    {"direction_routing", "direction_routing"}
  ]

  # {output suffix, replay summary field}
  @pressure_fields [
    {"branch_local_contact_contention_pressure", "branch_local_contact_contention_pressure"},
    {"branch_local_conflict_pressure", "branch_local_contact_contention_conflict_pressure"},
    {"branch_local_invalid_contact_input_pressure",
     "branch_local_invalid_contact_input_pressure"},
    {"branch_local_review_pressure", "branch_local_contact_contention_review_pressure"}
  ]

  def source_report_summary_fields(refresh_or_artifact, source_reports) do
    summary =
      ContactContention.branch_summary(refresh_or_artifact, fn ->
        Map.get(source_reports, @family, %{})
      end)

    source_report_fields(source_reports, summary)
  end

  def source_report_fields(source_reports, summary) do
    fields = SourceReportProjection.project(source_reports, @family, @prefix, @summary_fields)

    raw =
      Map.new(@raw_fields, fn {field, operation} ->
        {field, SourceReportProjection.value(operation, source_reports, @family, field)}
      end)

    correlated =
      Summary.correlate(
        fields[@prefix <> "conflict_group_count"],
        fields[@prefix <> "invalid_contact_input_count"],
        raw
      )

    fields
    |> Map.merge(
      Map.new(@correlated_fields, fn {suffix, field} -> {@prefix <> suffix, correlated[field]} end)
    )
    |> Map.merge(
      Map.new(@pressure_fields, fn {suffix, field} ->
        {@prefix <> suffix, Map.get(summary, field)}
      end)
    )
    |> Map.reject(fn {_key, value} -> is_nil(value) end)
  end
end
