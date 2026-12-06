defmodule OrbitalDynamics.CampaignEvidence.Families.QualityGate.Provenance do
  @moduledoc """
  The provenance stage of the quality gate family (see `OrbitalDynamics.CampaignEvidence.Families.Provenance`).
  """

  alias OrbitalDynamics.CampaignEvidence.Families.TimelinePublicationContext.Provenance,
    as: Context

  @key "quality_gate_report"
  @prefix "source_report_quality_gate_"

  @counts ~w(
    gate_count passed_gate_count review_gate_count analysis_gate_count blocked_gate_count
    non_passed_gate_count ready_for_import_count manifest_review_required_count
    blocked_import_count missing_import_count invalid_scheduler_handoff_count
    operator_training_requirement_count source_readiness_report_count
    resource_availability_pressure_count
  )
  @maps ~w(
    readiness_level_counts import_classification_counts status_counts analysis_mode_counts
    gate_status_counts gate_classification_counts freshness_status_counts
    schema_validation_status_counts operator_training_requirement_counts import_status_counts
    scheduler_handoff_status_counts source_summary_model_counts
    source_summary_schema_contract_counts source_artifact_type_counts
    quality_gate_row_ids_by_status quality_gate_ids_by_status
    quality_gate_row_ids_by_classification quality_gate_ids_by_classification
    resource_availability_reason_counts station_availability_reason_counts
    resource_blocking_dimension_counts blocked_contact_ids_by_blocking_dimension
    blocked_contact_ids_by_spacecraft_id blocked_contact_ids_by_status
  )
  @lists ~w(
    freshness_status_ids schema_validation_status_ids
    failed_schema_validation_quality_gate_row_ids schema_validation_gate_ids
    operator_training_requirement_ids required_operator_roles required_training_ids
    required_certification_ids required_qualification_ids review_only_quality_gate_row_ids
    operator_training_gate_ids import_status_ids scheduler_handoff_status_ids passed_gate_ids
    review_required_gate_ids analysis_only_gate_ids blocked_gate_ids non_passed_gate_ids
    non_passed_quality_gate_row_ids stale_or_unknown_freshness_quality_gate_row_ids
    import_preparation_quality_gate_row_ids blocked_import_quality_gate_row_ids
    import_readiness_gate_ids resource_availability_reason_ids
    station_availability_reason_ids unavailable_resource_reason_ids
  )
  # {row id field (also the fallback summary field), quality_gate_row_ids_by_status key}
  @status_row_ids [
    {"review_required_quality_gate_row_ids", "review_required"},
    {"blocked_quality_gate_row_ids", "blocked"},
    {"ready_quality_gate_row_ids", "passed"},
    {"analysis_only_quality_gate_row_ids", "analysis_only"}
  ]
  @resource_maps ~w(
    resource_blocking_dimension_counts blocked_contact_ids_by_blocking_dimension
    blocked_contact_ids_by_spacecraft_id blocked_contact_ids_by_status
  )

  @doc "The provenance declaration."
  def declaration do
    %{
      key: @key,
      name: "quality_gate",
      replay: %{
        contract: "quality_gate_report.v2",
        steps:
          [
            {:copy,
             Enum.map(@counts, &{&1, :integer}) ++
               Enum.map(@maps, &{&1, :map}) ++ Enum.map(@lists, &{&1, :list})},
            {:fun,
             fn summary, _fields ->
               Map.new(@status_row_ids, fn {field, status} ->
                 {field, status_row_ids(summary, status, field)}
               end)
             end}
          ] ++ Context.steps(false),
        flags:
          [
            {"branch_local_review_pressure",
             [
               {:positive_sum, ["review_gate_count", "blocked_gate_count"]},
               {:any_nonempty_map,
                ~w(readiness_level_counts import_classification_counts status_counts
                   analysis_mode_counts gate_status_counts gate_classification_counts)}
             ]},
            {"branch_local_import_pressure",
             [
               {:positive_sum,
                ~w(manifest_review_required_count missing_import_count blocked_import_count
                   invalid_scheduler_handoff_count)},
               {:any_nonempty_map, ~w(import_status_counts scheduler_handoff_status_counts)}
             ]},
            {"branch_local_resource_pressure",
             [
               {:positive, "resource_availability_pressure_count"},
               {:any_nonempty_map,
                ~w(resource_availability_reason_counts station_availability_reason_counts) ++
                  @resource_maps},
               {:any_nonempty_list,
                ~w(resource_availability_reason_ids station_availability_reason_ids
                   unavailable_resource_reason_ids)}
             ]}
          ] ++ Context.flags()
      },
      projection: %{
        prefix: @prefix,
        branch: true,
        identity: true,
        flags:
          ~w(branch_local_review_pressure branch_local_import_pressure branch_local_resource_pressure) ++
            Context.projection_flags(),
        fields: projection_fields()
      },
      also: fn source_reports ->
        source_reports
        |> status_row_id_fields()
        |> Map.merge(Context.projected_fields(source_reports, @key, @prefix))
      end
    }
  end

  defp projection_fields do
    counts =
      ~w(gate_count passed_gate_count review_gate_count analysis_gate_count blocked_gate_count
         ready_for_import_count manifest_review_required_count blocked_import_count
         missing_import_count invalid_scheduler_handoff_count resource_availability_pressure_count
         source_readiness_report_count)

    count_maps =
      ~w(readiness_level_counts import_classification_counts status_counts analysis_mode_counts
         gate_status_counts gate_classification_counts freshness_status_counts
         schema_validation_status_counts import_status_counts scheduler_handoff_status_counts
         source_summary_model_counts source_summary_schema_contract_counts
         source_artifact_type_counts adapter_boundary_status_counts
         resource_availability_reason_counts station_availability_reason_counts
         resource_blocking_dimension_counts)

    lists =
      ~w(freshness_status_ids schema_validation_status_ids
         failed_schema_validation_quality_gate_row_ids schema_validation_gate_ids
         import_status_ids scheduler_handoff_status_ids
         stale_or_unknown_freshness_quality_gate_row_ids import_preparation_quality_gate_row_ids
         blocked_import_quality_gate_row_ids import_readiness_gate_ids
         resource_availability_reason_ids station_availability_reason_ids
         unavailable_resource_reason_ids)

    list_maps =
      ~w(quality_gate_row_ids_by_status quality_gate_ids_by_status
         blocked_contact_ids_by_blocking_dimension blocked_contact_ids_by_spacecraft_id
         blocked_contact_ids_by_status)

    Enum.map(counts, &{&1, :count}) ++
      Enum.map(count_maps, &{&1, :merge_count_maps}) ++
      Enum.map(lists, &{&1, :merge_string_lists}) ++
      Enum.map(list_maps, &{&1, :merge_string_list_maps})
  end

  # Unlike the merged string lists, an empty result stays [] while the family is present.
  defp status_row_id_fields(source_reports) do
    if Map.has_key?(source_reports, @key) do
      Map.new(@status_row_ids, fn {field, status} ->
        ids =
          source_reports
          |> Map.take([@key])
          |> Map.values()
          |> Enum.flat_map(&status_row_ids(&1, status, field))
          |> Enum.reject(&(&1 in [nil, ""]))
          |> Enum.map(&to_string/1)
          |> Enum.uniq()
          |> Enum.sort()

        {@prefix <> field, ids}
      end)
    else
      %{}
    end
  end

  # The row ids of `status`, from the row ids by status when the summary has them.
  defp status_row_ids(summary, status, fallback_field) do
    ids =
      case Map.get(summary, "quality_gate_row_ids_by_status") do
        %{} = row_ids_by_status -> Map.get(row_ids_by_status, status)
        _row_ids_by_status -> Map.get(summary, fallback_field)
      end

    if is_list(ids), do: ids, else: []
  end
end
