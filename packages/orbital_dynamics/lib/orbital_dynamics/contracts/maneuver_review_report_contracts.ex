defmodule OrbitalDynamics.Contracts.ManeuverReviewReportContracts do
  @moduledoc false

  import OrbitalDynamics.Artifact.CollectionAggregation, only: [frequency_map: 2]
  import OrbitalDynamics.Artifact.CollectionValidation, only: [validate_rows: 4]

  import OrbitalDynamics.Artifact.PrimitiveValidation,
    only: [
      error: 2,
      expect_equal: 5,
      expect_field_equals: 6,
      expect_non_negative_integer: 4,
      expect_number: 4,
      expect_number_vector: 3,
      expect_one_of: 5,
      expect_optional_non_negative_integer: 4,
      expect_optional_number: 4,
      expect_optional_type: 5,
      expect_type: 5,
      require_fields: 4,
      validate_string_list_items: 4
    ]

  import OrbitalDynamics.Artifact.StableIdValidation,
    only: [
      reject_duplicate_ids: 3,
      validate_optional_stable_id_list: 4,
      validate_stable_ids: 4
    ]

  alias OrbitalDynamics.Artifact.JsonSafety

  def validate(issues, path, report, maneuver_review_report_model_limits)
      when is_list(maneuver_review_report_model_limits) do
    case JsonSafety.errors(report, path) do
      [] ->
        validate_json_safe(
          issues,
          path,
          report,
          maneuver_review_report_model_limits
        )

      safety_issues ->
        safety_issues ++ issues
    end
  end

  defp validate_json_safe(issues, path, report, maneuver_review_report_model_limits) do
    issues
    |> expect_equal(path, report, "schema_contract", "maneuver_review_report.v1")
    |> expect_equal(path, report, "model", "artifact_only_maneuver_review_report")
    |> expect_type(path, report, "source", :binary)
    |> validate_stable_ids(path, report, ["source_artifact_id"])
    |> expect_non_negative_integer(path, report, "maneuver_count")
    |> expect_non_negative_integer(path, report, "review_required_count")
    |> expect_number(path, report, "total_delta_v_km_s")
    |> expect_optional_non_negative_integer(
      path,
      report,
      "invalid_maneuver_recommendation_count"
    )
    |> expect_optional_type(path, report, "invalid_maneuver_recommendation_ids", :list)
    |> validate_optional_stable_id_list(
      path,
      report,
      "invalid_maneuver_recommendation_ids"
    )
    |> expect_optional_non_negative_integer(
      path,
      report,
      "execution_uncertainty_declared_count"
    )
    |> expect_optional_non_negative_integer(
      path,
      report,
      "execution_uncertainty_missing_count"
    )
    |> expect_optional_type(path, report, "approval_status_counts", :map)
    |> expect_optional_type(path, report, "required_operator_action_counts", :map)
    |> expect_optional_type(path, report, "model_limits", :list)
    |> validate_string_list_items(path, report, "model_limits")
    |> validate_model_limits(path, report, maneuver_review_report_model_limits)
    |> expect_type(path, report, "rows", :list)
    |> expect_type(path, report, "assumptions", :map)
    |> validate_counts(path, report)
    |> validate_unique_row_identities(path, Map.get(report, "rows", []))
    |> validate_rows(
      path <> ".rows",
      Map.get(report, "rows", []),
      &validate_row/3
    )
  end

  defp validate_unique_row_identities(issues, path, rows) when is_list(rows) do
    report_ids =
      rows
      |> Enum.filter(&is_map/1)
      |> Enum.map(&Map.get(&1, "id"))
      |> Enum.filter(&is_binary/1)

    maneuver_identities =
      rows
      |> Enum.filter(&is_map/1)
      |> Enum.map(&{Map.get(&1, "scenario_id"), Map.get(&1, "maneuver_id")})
      |> Enum.filter(fn {scenario_id, maneuver_id} ->
        is_binary(scenario_id) and is_binary(maneuver_id)
      end)

    duplicate_maneuver_identities =
      maneuver_identities
      |> Enum.frequencies()
      |> Enum.filter(fn {_identity, count} -> count > 1 end)
      |> Enum.map(fn {identity, _count} -> identity end)
      |> Enum.sort()

    colliding_public_row_ids =
      maneuver_identities
      |> Enum.uniq()
      |> Enum.group_by(&maneuver_review_row_id/1)
      |> Enum.filter(fn {_public_row_id, semantic_identities} ->
        length(semantic_identities) > 1
      end)
      |> Enum.map(fn {public_row_id, semantic_identities} ->
        {public_row_id, Enum.sort(semantic_identities)}
      end)
      |> Enum.sort()

    issues = reject_duplicate_ids(issues, path <> ".rows", report_ids)

    issues =
      if duplicate_maneuver_identities == [] do
        issues
      else
        [
          error(
            path <> ".rows",
            "must not contain duplicate maneuver identities: #{inspect(duplicate_maneuver_identities)}"
          )
          | issues
        ]
      end

    if colliding_public_row_ids == [] do
      issues
    else
      [
        error(
          path <> ".rows",
          "must not contain distinct maneuver identities that project to the same public row ID: #{inspect(colliding_public_row_ids)}"
        )
        | issues
      ]
    end
  end

  defp validate_unique_row_identities(issues, _path, _rows), do: issues

  defp validate_counts(issues, path, report) do
    rows =
      report
      |> Map.get("rows", [])
      |> Enum.filter(&is_map/1)

    invalid_ids =
      rows
      |> Enum.filter(&(&1["invalid_maneuver_recommendation"] == true))
      |> Enum.map(&Map.get(&1, "maneuver_id"))

    issues
    |> expect_field_equals(path, report, "maneuver_count", length(rows))
    |> expect_field_equals(path, report, "review_required_count", length(rows))
    |> expect_field_equals(
      path,
      report,
      "invalid_maneuver_recommendation_count",
      length(invalid_ids)
    )
    |> expect_field_equals(
      path,
      report,
      "invalid_maneuver_recommendation_ids",
      invalid_ids,
      "must match invalid maneuver recommendation row IDs"
    )
    |> expect_field_equals(
      path,
      report,
      "execution_uncertainty_declared_count",
      Enum.count(rows, &(&1["execution_uncertainty_status"] == "declared"))
    )
    |> expect_field_equals(
      path,
      report,
      "execution_uncertainty_missing_count",
      Enum.count(rows, &(&1["execution_uncertainty_status"] == "missing"))
    )
    |> expect_field_equals(
      path,
      report,
      "total_delta_v_km_s",
      total_delta_v(rows),
      "must equal row-derived total_delta_v_km_s"
    )
    |> expect_field_equals(
      path,
      report,
      "approval_status_counts",
      frequency_map(rows, "approval_status"),
      "must equal row-derived approval_status_counts"
    )
    |> expect_field_equals(
      path,
      report,
      "required_operator_action_counts",
      frequency_map(rows, "required_operator_action"),
      "must equal row-derived required_operator_action_counts"
    )
  end

  defp validate_model_limits(issues, path, report, maneuver_review_report_model_limits) do
    expect_field_equals(
      issues,
      path,
      report,
      "model_limits",
      maneuver_review_report_model_limits,
      "must match maneuver review report model limits"
    )
  end

  defp total_delta_v(rows) do
    rows
    |> Enum.map(&Map.get(&1, "delta_v_magnitude_km_s"))
    |> Enum.filter(&is_number/1)
    |> Enum.sum()
  end

  defp expect_field_equals(issues, path, map, field, nil),
    do: expect_field_equals(issues, path, map, field, nil, nil)

  defp expect_field_equals(issues, path, map, field, expected),
    do: expect_field_equals(issues, path, map, field, expected, "must equal #{expected}")

  defp validate_row(issues, path, row) do
    issues
    |> require_fields(path, row, [
      "id",
      "rank",
      "maneuver_id",
      "scenario_id",
      "maneuver_type",
      "epoch_s",
      "frame",
      "delta_v_km_s",
      "maneuver_model",
      "approval_status",
      "required_operator_action",
      "reason",
      "execution_boundary",
      "source_recommendation"
    ])
    |> validate_stable_ids(path, row, ["id", "maneuver_id", "scenario_id"])
    |> validate_public_row_id_binding(path, row)
    |> expect_number(path, row, "rank")
    |> expect_type(path, row, "maneuver_type", :binary)
    |> expect_number(path, row, "epoch_s")
    |> expect_optional_type(path, row, "epoch_scale", :binary)
    |> expect_type(path, row, "frame", :binary)
    |> expect_number_vector(path <> ".delta_v_km_s", Map.get(row, "delta_v_km_s"))
    |> expect_optional_number(path, row, "delta_v_magnitude_km_s")
    |> expect_type(path, row, "maneuver_model", :binary)
    |> expect_one_of(path, row, "approval_status", [
      "operator_review_required",
      "auto_approvable",
      "blocked_by_policy"
    ])
    |> expect_optional_type(path, row, "execution_uncertainty_status", :binary)
    |> expect_type(path, row, "required_operator_action", :binary)
    |> expect_type(path, row, "reason", :binary)
    |> expect_type(path, row, "execution_boundary", :binary)
    |> expect_type(path, row, "source_recommendation", :map)
  end

  defp validate_public_row_id_binding(issues, path, row) do
    case {Map.get(row, "id"), Map.get(row, "scenario_id"), Map.get(row, "maneuver_id")} do
      {public_row_id, scenario_id, maneuver_id}
      when is_binary(public_row_id) and is_binary(scenario_id) and is_binary(maneuver_id) ->
        expected_public_row_id = maneuver_review_row_id(scenario_id, maneuver_id)

        if public_row_id == expected_public_row_id do
          issues
        else
          [
            error(
              path <> ".id",
              "must equal the public row ID projected from scenario_id and maneuver_id: #{inspect(expected_public_row_id)}"
            )
            | issues
          ]
        end

      _identity ->
        issues
    end
  end

  defp maneuver_review_row_id({scenario_id, maneuver_id}),
    do: maneuver_review_row_id(scenario_id, maneuver_id)

  defp maneuver_review_row_id(scenario_id, maneuver_id),
    do: "maneuver_review:#{scenario_id}:#{maneuver_id}"
end
