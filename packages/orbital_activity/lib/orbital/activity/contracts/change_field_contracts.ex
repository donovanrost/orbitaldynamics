defmodule Orbital.Activity.Contracts.ChangeFieldContracts do
  @moduledoc """
  Generic validation of the row-level change vocabulary (`changed_fields`, `candidate_diff_changed_fields`, `semantic_change_details`, `semantic_change_reasons`). Shared by candidate diffs, timeline rows and branch events; it knows nothing about campaign producers.
  """

  import Orbital.Artifact.PrimitiveValidation,
    only: [
      error: 2,
      expect_field_at_least: 5,
      expect_field_equals: 6,
      expect_optional_integer: 4,
      expect_optional_type: 5,
      expect_type: 5,
      require_fields: 4,
      validate_string_list_items: 4
    ]

  defp expect_field_equals(issues, path, map, field, expected),
    do: expect_field_equals(issues, path, map, field, expected, "must equal #{expected}")

  def validate_semantic_change_details(issues, path, row) do
    case Map.get(row, "semantic_change_details") do
      nil ->
        issues

      details when is_list(details) ->
        details
        |> Enum.with_index()
        |> Enum.reduce(issues, fn {detail, index}, acc ->
          validate_semantic_change_detail(
            acc,
            "#{path}.semantic_change_details[#{index}]",
            detail
          )
        end)

      _value ->
        [error("#{path}.semantic_change_details", "must be a list") | issues]
    end
  end

  def validate_changed_fields(issues, path, row) do
    issues
    |> expect_optional_type(path, row, "changed_fields", :list)
    |> validate_string_list_items(path, row, "changed_fields")
    |> expect_optional_type(path, row, "candidate_diff_changed_fields", :list)
    |> validate_string_list_items(path, row, "candidate_diff_changed_fields")
    |> expect_optional_integer(path, row, "candidate_diff_changed_field_count")
    |> expect_field_at_least(path, row, "candidate_diff_changed_field_count", 0)
    |> validate_changed_field_aliases(path, row)
    |> validate_changed_field_count(path, row)
    |> validate_semantic_change_reasons(path, row)
  end

  defp validate_semantic_change_detail(issues, path, %{} = detail) do
    issues
    |> require_fields(path, detail, [
      "field",
      "reason",
      "prior_value",
      "refreshed_value"
    ])
    |> expect_type(path, detail, "field", :binary)
    |> expect_type(path, detail, "reason", :binary)
    |> expect_optional_type(path, detail, "prior_path", :binary)
    |> expect_optional_type(path, detail, "refreshed_path", :binary)
  end

  defp validate_semantic_change_detail(issues, path, _detail),
    do: [error(path, "must be an object") | issues]

  defp validate_changed_field_aliases(issues, path, row) do
    case {Map.get(row, "changed_fields"), Map.get(row, "candidate_diff_changed_fields")} do
      {changed_fields, candidate_diff_changed_fields}
      when is_list(changed_fields) and is_list(candidate_diff_changed_fields) ->
        expect_field_equals(
          issues,
          path,
          row,
          "candidate_diff_changed_fields",
          changed_fields,
          "must match changed_fields"
        )

      _fields ->
        issues
    end
  end

  defp validate_changed_field_count(issues, path, row) do
    case {Map.get(row, "candidate_diff_changed_fields"),
          Map.get(row, "candidate_diff_changed_field_count")} do
      {fields, count} when is_list(fields) and is_integer(count) ->
        expect_field_equals(
          issues,
          path,
          row,
          "candidate_diff_changed_field_count",
          length(fields)
        )

      _fields_or_count ->
        issues
    end
  end

  defp validate_semantic_change_reasons(issues, path, row) do
    case {Map.get(row, "semantic_change_reasons"), Map.get(row, "semantic_change_details")} do
      {reasons, details} when is_list(reasons) and is_list(details) ->
        detail_reasons =
          details
          |> Enum.filter(&is_map/1)
          |> Enum.map(&Map.get(&1, "reason"))

        expect_field_equals(
          issues,
          path,
          row,
          "semantic_change_reasons",
          detail_reasons,
          "must match semantic_change_details reasons"
        )

      _reasons_or_details ->
        issues
    end
  end
end
