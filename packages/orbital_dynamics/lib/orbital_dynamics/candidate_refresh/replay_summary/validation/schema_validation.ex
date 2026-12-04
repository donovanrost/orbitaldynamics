defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.Validation.SchemaValidation do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.Validation.Common

  @name "schema_validation"

  @pressure_fields ~w(
    branch_local_validation_pressure branch_local_schema_error_pressure
    branch_local_schema_warning_pressure branch_local_remediation_pressure
  )

  @source_report_fields [
    {"status_counts", :merge_count_maps, "status_counts"},
    {"validated_contract_counts", :merge_count_maps, "validated_contract_counts"},
    {"mode_counts", :merge_count_maps, "validation_mode_counts"},
    {"error_count", :count, "error_count"},
    {"warning_count", :count, "warning_count"},
    {"remediation_count", :count, "remediation_count"},
    {"remediation_action_counts", :merge_count_maps, "remediation_action_counts"},
    {"remediation_category_counts", :merge_count_maps, "remediation_category_counts"},
    {"remediation_path_counts", :merge_count_maps, "remediation_path_counts"}
  ]

  @count_fields ~w(error_count warning_count remediation_count)
  @validation_map_fields ~w(status_counts validated_contract_counts validation_mode_counts)
  @remediation_map_fields ~w(
    remediation_action_counts remediation_category_counts remediation_path_counts
  )

  def from_refresh(refresh_or_artifact),
    do: Common.replay(refresh_or_artifact, @name, &summary/3)

  def source_report_fields(refresh_or_artifact, source_reports) do
    Common.source_report_fields(
      refresh_or_artifact,
      source_reports,
      @name,
      &summary/3,
      @pressure_fields,
      @source_report_fields
    )
  end

  def summary(validation_summary, summary_source, replay_scope) do
    fields =
      Map.new(@count_fields, &{&1, Common.summary_integer(validation_summary, &1)})
      |> Map.merge(
        Map.new(
          @validation_map_fields ++ @remediation_map_fields,
          &{&1, Map.get(validation_summary, &1, %{})}
        )
      )

    present? = &(map_size(Map.fetch!(fields, &1)) > 0)
    status_count = &Common.summary_integer(fields["status_counts"], &1)

    remediation_map_pressure = Enum.any?(@remediation_map_fields, present?)

    schema_error_pressure =
      status_count.("fail") + status_count.("error") + fields["error_count"] > 0

    schema_warning_pressure = status_count.("warning") + fields["warning_count"] > 0
    remediation_pressure = fields["remediation_count"] > 0 or remediation_map_pressure
    validation_map_pressure = Enum.any?(@validation_map_fields, present?)

    Common.summary(
      @name,
      validation_summary,
      summary_source,
      replay_scope,
      Map.merge(fields, %{
        "branch_local_validation_pressure" =>
          schema_error_pressure or schema_warning_pressure or remediation_pressure or
            validation_map_pressure,
        "branch_local_schema_error_pressure" => schema_error_pressure,
        "branch_local_schema_warning_pressure" => schema_warning_pressure,
        "branch_local_remediation_pressure" => remediation_pressure
      })
    )
  end
end
