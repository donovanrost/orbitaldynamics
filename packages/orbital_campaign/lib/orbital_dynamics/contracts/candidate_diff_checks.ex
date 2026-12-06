defmodule OrbitalDynamics.CandidateRefresh.DiffChecks do
  @moduledoc false

  import Orbital.Artifact.CollectionValidation,
    only: [validate_optional_rows: 4, validate_rows: 4]

  import Orbital.Artifact.StableIdValidation,
    only: [validate_optional_stable_id_list: 4, validate_stable_ids: 4]

  import Orbital.Artifact.PrimitiveValidation,
    only: [
      error: 2,
      expect_equal: 5,
      expect_field_equals: 6,
      expect_non_negative_integer: 4,
      expect_one_of: 5,
      expect_optional_list: 4,
      expect_optional_non_negative_integer: 4,
      expect_optional_number: 4,
      expect_optional_type: 5,
      expect_type: 5,
      require_fields: 4,
      validate_interval: 3,
      validate_string_list_items: 4
    ]

  alias Orbital.Activity.Contracts.ChangeFieldContracts
  alias Orbital.Activity.Contracts.ScopedContextFieldContracts
  alias Orbital.Artifact.CollectionAggregation

  def validate_optional_report(issues, _path, nil), do: issues

  def validate_optional_report(issues, path, %{} = report) do
    issues
    |> require_fields(path, report, [
      "schema_contract",
      "model",
      "prior_candidate_count",
      "refreshed_candidate_count",
      "retained_candidate_count",
      "new_candidate_count",
      "invalidated_candidate_count",
      "retained_candidates",
      "new_candidates",
      "invalidated_candidates"
    ])
    |> expect_equal(path, report, "schema_contract", "candidate_diff_report.v1")
    |> expect_equal(
      path,
      report,
      "model",
      "candidate_id_set_diff_with_semantic_change_reasons"
    )
    |> expect_non_negative_integer(path, report, "prior_candidate_count")
    |> expect_non_negative_integer(path, report, "refreshed_candidate_count")
    |> expect_non_negative_integer(path, report, "retained_candidate_count")
    |> expect_non_negative_integer(path, report, "new_candidate_count")
    |> expect_non_negative_integer(path, report, "invalidated_candidate_count")
    |> expect_type(path, report, "retained_candidates", :list)
    |> expect_type(path, report, "new_candidates", :list)
    |> expect_type(path, report, "invalidated_candidates", :list)
    |> expect_optional_type(path, report, "model_limits", :list)
    |> expect_optional_non_negative_integer(
      path,
      report,
      "valid_prior_candidate_count"
    )
    |> expect_optional_non_negative_integer(
      path,
      report,
      "invalid_prior_candidate_input_count"
    )
    |> expect_optional_type(path, report, "invalid_prior_candidate_input_ids", :list)
    |> expect_optional_type(path, report, "source_window_lineage", :list)
    |> validate_optional_stable_id_list(
      path,
      report,
      "invalid_prior_candidate_input_ids"
    )
    |> validate_string_list_items(path, report, "model_limits")
    |> validate_report_model_limits(path, report)
    |> validate_rows(
      path <> ".retained_candidates",
      Map.get(report, "retained_candidates", []),
      fn acc, row_path, row -> validate_row(acc, row_path, row) end
    )
    |> validate_rows(
      path <> ".new_candidates",
      Map.get(report, "new_candidates", []),
      fn acc, row_path, row -> validate_row(acc, row_path, row) end
    )
    |> validate_rows(
      path <> ".invalidated_candidates",
      Map.get(report, "invalidated_candidates", []),
      fn acc, row_path, row -> validate_invalidated_candidate(acc, row_path, row) end
    )
    |> validate_optional_rows(
      path <> ".source_window_lineage",
      Map.get(report, "source_window_lineage"),
      fn acc, row_path, row ->
        Orbital.Resources.Contracts.SourceWindowLineageContracts.validate_source_window_lineage(
          acc,
          row_path,
          row
        )
      end
    )
    |> validate_report_counts(path, report)
    |> validate_report_lineage(path, report)
  end

  def validate_optional_report(issues, path, _report),
    do: [error(path, "must be an object") | issues]

  # Semantic-only entry points for the specs (CandidateDiffReportSpec, CandidateDiffRowSpec,
  # InvalidatedCandidateSpec): required fields, types, enums and ranges are derived there. The
  # full validators below stay for unconverted embedders (campaign repair).
  def validate_report_semantics(issues, path, report) do
    issues
    |> validate_rows(
      path <> ".retained_candidates",
      Map.get(report, "retained_candidates", []),
      fn acc, row_path, row -> validate_row_semantics(acc, row_path, row) end
    )
    |> validate_rows(
      path <> ".new_candidates",
      Map.get(report, "new_candidates", []),
      fn acc, row_path, row -> validate_row_semantics(acc, row_path, row) end
    )
    |> validate_rows(
      path <> ".invalidated_candidates",
      Map.get(report, "invalidated_candidates", []),
      fn acc, row_path, row -> validate_invalidated_candidate_semantics(acc, row_path, row) end
    )
    |> validate_report_model_limits(path, report)
    |> validate_optional_rows(
      path <> ".source_window_lineage",
      Map.get(report, "source_window_lineage"),
      fn acc, row_path, row ->
        Orbital.Resources.Contracts.SourceWindowLineageContracts.validate_source_window_lineage_semantics(
          acc,
          row_path,
          row
        )
      end
    )
    |> validate_report_counts(path, report)
    |> validate_report_lineage(path, report)
  end

  def validate_row_semantics(issues, path, candidate) do
    issues
    |> validate_candidate_refresh_scoped_context_fields(path, candidate)
    |> ChangeFieldContracts.validate_semantic_change_details(path, candidate)
    |> ChangeFieldContracts.validate_changed_fields(path, candidate)
  end

  def validate_invalidated_candidate_semantics(issues, path, candidate) do
    issues
    |> validate_interval(path, candidate)
    |> validate_invalidated_candidate_source_target(path, candidate)
    |> validate_row_semantics(path, candidate)
  end

  def validate_row(issues, path, candidate) do
    issues
    |> require_fields(path, candidate, ["id", "type", "scenario_id", "diff_reason"])
    |> validate_stable_ids(path, candidate, [
      "id",
      "scenario_id",
      "target_id",
      "ground_station_id",
      "source_target_id",
      "matched_prior_candidate_id",
      "source_window_id"
    ])
    |> expect_one_of(path, candidate, "diff_reason", [
      "present_in_prior_candidate_set",
      "present_in_prior_candidate_set_with_semantic_changes",
      "not_present_in_prior_candidate_set",
      "semantically_similar_prior_candidate_changed",
      "ambiguous_semantic_prior_candidate_match"
    ])
    |> expect_optional_number(path, candidate, "starts_at_s")
    |> expect_optional_number(path, candidate, "ends_at_s")
    |> expect_optional_type(path, candidate, "direction", :binary)
    |> expect_optional_type(path, candidate, "source_target", :map)
    |> expect_optional_number(path, candidate, "target_latitude_deg")
    |> expect_optional_number(path, candidate, "target_longitude_deg")
    |> expect_optional_number(path, candidate, "target_minimum_elevation_deg")
    |> expect_optional_number(path, candidate, "target_priority")
    |> expect_optional_type(path, candidate, "target_priority_source", :binary)
    |> expect_optional_type(path, candidate, "target_priority_objective_ids", :list)
    |> validate_optional_stable_id_list(
      path,
      candidate,
      "target_priority_objective_ids"
    )
    |> expect_optional_type(path, candidate, "target_priority_objective_type", :binary)
    |> expect_optional_list(path, candidate, "semantic_change_reasons")
    |> validate_candidate_refresh_scoped_context_fields(path, candidate)
    |> ChangeFieldContracts.validate_semantic_change_details(path, candidate)
    |> ChangeFieldContracts.validate_changed_fields(path, candidate)
  end

  def validate_invalidated_candidate(issues, path, candidate) do
    issues
    |> require_fields(path, candidate, ["id", "invalidated_reason"])
    |> validate_stable_ids(path, candidate, [
      "id",
      "scenario_id",
      "target_id",
      "ground_station_id",
      "source_target_id",
      "replacement_candidate_id",
      "source_window_id"
    ])
    |> expect_optional_type(path, candidate, "direction", :binary)
    |> expect_optional_type(path, candidate, "source_target", :map)
    |> expect_optional_number(path, candidate, "target_latitude_deg")
    |> expect_optional_number(path, candidate, "target_longitude_deg")
    |> expect_optional_number(path, candidate, "target_minimum_elevation_deg")
    |> expect_optional_number(path, candidate, "target_priority")
    |> expect_optional_type(path, candidate, "target_priority_source", :binary)
    |> expect_optional_type(path, candidate, "target_priority_objective_ids", :list)
    |> validate_optional_stable_id_list(
      path,
      candidate,
      "target_priority_objective_ids"
    )
    |> expect_optional_type(path, candidate, "target_priority_objective_type", :binary)
    |> expect_optional_list(path, candidate, "semantic_change_reasons")
    |> expect_optional_number(path, candidate, "starts_at_s")
    |> expect_optional_number(path, candidate, "ends_at_s")
    |> validate_interval(path, candidate)
    |> validate_invalidated_candidate_source_target(path, candidate)
    |> validate_candidate_refresh_scoped_context_fields(path, candidate)
    |> ChangeFieldContracts.validate_semantic_change_details(path, candidate)
    |> ChangeFieldContracts.validate_changed_fields(path, candidate)
  end

  defp validate_report_model_limits(issues, path, report) do
    case Map.get(report, "model_limits") do
      nil ->
        issues

      :null ->
        issues

      limits when is_list(limits) ->
        if limits == OrbitalDynamics.CandidateRefresh.model_limits() do
          issues
        else
          [
            error("#{path}.model_limits", "must match candidate refresh model limits")
            | issues
          ]
        end

      _value ->
        issues
    end
  end

  defp validate_report_counts(issues, path, report) do
    retained = report |> Map.get("retained_candidates", []) |> Enum.filter(&is_map/1)
    added = report |> Map.get("new_candidates", []) |> Enum.filter(&is_map/1)
    invalidated = report |> Map.get("invalidated_candidates", []) |> Enum.filter(&is_map/1)

    issues
    |> expect_field_equals(path, report, "retained_candidate_count", length(retained))
    |> expect_field_equals(path, report, "new_candidate_count", length(added))
    |> expect_field_equals(
      path,
      report,
      "invalidated_candidate_count",
      length(invalidated)
    )
    |> expect_field_equals(
      path,
      report,
      "refreshed_candidate_count",
      length(retained) + length(added),
      "must equal retained_candidate_count plus new_candidate_count"
    )
    |> expect_field_equals(
      path,
      report,
      "prior_candidate_count",
      row_count_sum(report, [
        "valid_prior_candidate_count",
        "invalid_prior_candidate_input_count"
      ]),
      "must equal valid plus invalid prior candidate counts"
    )
    |> expect_field_equals(
      path,
      report,
      "invalid_prior_candidate_input_count",
      list_count(report, "invalid_prior_candidate_input_ids")
    )
  end

  defp validate_invalidated_candidate_source_target(
         issues,
         path,
         %{"source_target" => %{} = source_target} = candidate
       ) do
    issues
    |> validate_stable_ids(path <> ".source_target", source_target, ["id"])
    |> expect_field_equals(
      path,
      candidate,
      "source_target_id",
      Map.get(source_target, "id"),
      "must match source_target.id"
    )
    |> expect_field_equals(
      path,
      candidate,
      "target_id",
      Map.get(source_target, "id"),
      "must match source_target.id"
    )
    |> expect_field_equals(
      path,
      candidate,
      "target_latitude_deg",
      Map.get(source_target, "latitude_deg"),
      "must match source_target.latitude_deg"
    )
    |> expect_field_equals(
      path,
      candidate,
      "target_longitude_deg",
      Map.get(source_target, "longitude_deg"),
      "must match source_target.longitude_deg"
    )
    |> expect_field_equals(
      path,
      candidate,
      "target_minimum_elevation_deg",
      Map.get(source_target, "minimum_elevation_deg"),
      "must match source_target.minimum_elevation_deg"
    )
  end

  defp validate_invalidated_candidate_source_target(issues, _path, _candidate),
    do: issues

  defp validate_report_lineage(issues, path, report) do
    candidates =
      ["retained_candidates", "new_candidates", "invalidated_candidates"]
      |> Enum.flat_map(fn field -> Map.get(report, field, []) end)
      |> Enum.filter(&is_map/1)
      |> Map.new(fn candidate -> {Map.get(candidate, "id"), candidate} end)

    report
    |> Map.get("source_window_lineage", [])
    |> case do
      rows when is_list(rows) ->
        rows
        |> Enum.with_index()
        |> Enum.reduce(issues, fn {lineage, index}, acc ->
          candidate_activity_id =
            if is_map(lineage), do: Map.get(lineage, "candidate_activity_id")

          candidate = candidates[candidate_activity_id]

          cond do
            is_map(lineage) and is_nil(candidate) ->
              [
                error(
                  "#{path}.source_window_lineage[#{index}].candidate_activity_id",
                  "must match a candidate diff row"
                )
                | acc
              ]

            is_map(lineage) and is_map(candidate) and
                Map.get(lineage, "source_window_id") != Map.get(candidate, "source_window_id") ->
              [
                error(
                  "#{path}.source_window_lineage[#{index}].source_window_id",
                  "must match candidate activity source_window_id"
                )
                | acc
              ]

            true ->
              acc
          end
        end)

      _rows ->
        issues
    end
  end

  defp list_count(map, field),
    do: CollectionAggregation.list_count(map, field)

  defp row_count_sum(report, fields),
    do: CollectionAggregation.row_count_sum(report, fields)

  defp validate_candidate_refresh_scoped_context_fields(issues, path, row),
    do: ScopedContextFieldContracts.validate(issues, path, row)

  defp expect_field_equals(issues, path, map, field, nil),
    do: expect_field_equals(issues, path, map, field, nil, nil)

  defp expect_field_equals(issues, path, map, field, expected),
    do: expect_field_equals(issues, path, map, field, expected, "must equal #{expected}")
end
