defmodule Orbital.Resources.Contracts.SourceWindowLineageContracts do
  @moduledoc """
  Generic validation of `source_window` and `source_window_lineage` rows embedded in planning and campaign artifacts. It knows nothing about campaign producers.
  """

  import Orbital.Artifact.CollectionValidation, only: [validate_rows: 4]
  import Orbital.Artifact.StableIdValidation, only: [validate_stable_ids: 4]

  import Orbital.Artifact.PrimitiveValidation,
    only: [
      error: 2,
      expect_equal: 5,
      expect_field_equals: 6,
      expect_optional_number: 4,
      expect_optional_type: 5,
      require_fields: 4
    ]

  alias Orbital.Activity.Contracts.ScopedContextFieldContracts

  def validate_optional_source_window_lineage(issues, _path, nil), do: issues

  def validate_optional_source_window_lineage(issues, path, lineage) when is_list(lineage) do
    validate_rows(issues, path, lineage, fn acc, row_path, row ->
      acc =
        if Map.has_key?(row, "schema_contract") do
          expect_equal(acc, row_path, row, "schema_contract", "source_window_lineage.v1")
        else
          acc
        end

      validate_source_window_lineage(acc, row_path, row)
    end)
  end

  def validate_optional_source_window_lineage(issues, path, _lineage),
    do: [error(path, "must be a list") | issues]

  def validate_source_window_lineage(issues, path, lineage) do
    issues
    |> require_fields(path, lineage, [
      "candidate_activity_id",
      "source_window_id",
      "source_window_type",
      "scenario_id"
    ])
    |> validate_stable_ids(path, lineage, [
      "candidate_activity_id",
      "source_window_id",
      "scenario_id"
    ])
    |> ScopedContextFieldContracts.validate(path, lineage)
    |> validate_source_window_lineage_identity(path, lineage)
    |> validate_source_window_lineage_source_window_context(path, lineage)
  end

  # Cross-field checks of one lineage row for callers that derive field shapes from a spec
  # (SourceWindowLineageSpec): source-window type identity and agreement of the embedded
  # source_window with the lineage.
  def validate_source_window_lineage_semantics(issues, path, lineage) do
    issues
    |> validate_source_window_lineage_identity(path, lineage)
    |> validate_source_window_lineage_context_agreement(path, lineage)
  end

  defp validate_source_window_lineage_context_agreement(
         issues,
         path,
         %{"source_window" => %{} = source_window} = lineage
       ) do
    issues
    |> expect_field_equals(
      path <> ".source_window",
      source_window,
      "id",
      Map.get(lineage, "source_window_id"),
      "must match lineage source_window_id"
    )
    |> expect_field_equals(
      path <> ".source_window",
      source_window,
      "type",
      Map.get(lineage, "source_window_type"),
      "must match lineage source_window_type"
    )
    |> expect_field_equals(
      path <> ".source_window",
      source_window,
      "scenario_id",
      Map.get(lineage, "scenario_id"),
      "must match lineage scenario_id"
    )
  end

  defp validate_source_window_lineage_context_agreement(issues, _path, _lineage), do: issues

  def validate_optional_source_window(issues, path, row, field) do
    case Map.get(row, field) do
      nil ->
        issues

      %{} = source_window ->
        validate_source_window(issues, "#{path}.#{field}", source_window)

      _value ->
        [error("#{path}.#{field}", "must be an object") | issues]
    end
  end

  def validate_optional_source_window_lineage(issues, path, row, field) do
    case Map.get(row, field) do
      nil ->
        issues

      %{} = lineage ->
        validate_source_window_lineage(issues, "#{path}.#{field}", lineage)

      _value ->
        [error("#{path}.#{field}", "must be an object") | issues]
    end
  end

  defp validate_source_window_lineage_identity(
         issues,
         path,
         %{"source_window_id" => source_window_id, "source_window_type" => source_window_type}
       )
       when is_binary(source_window_id) and is_binary(source_window_type) do
    if String.contains?(source_window_id, ":#{source_window_type}:") do
      issues
    else
      [
        error(
          path <> ".source_window_type",
          "must match source_window_id source-window type"
        )
        | issues
      ]
    end
  end

  defp validate_source_window_lineage_identity(issues, _path, _lineage), do: issues

  defp validate_source_window_lineage_source_window_context(
         issues,
         path,
         %{"source_window" => %{} = source_window} = lineage
       ) do
    issues
    |> validate_stable_ids(path <> ".source_window", source_window, [
      "id",
      "scenario_id",
      "target_id",
      "ground_station_id"
    ])
    |> expect_field_equals(
      path <> ".source_window",
      source_window,
      "id",
      Map.get(lineage, "source_window_id"),
      "must match lineage source_window_id"
    )
    |> expect_field_equals(
      path <> ".source_window",
      source_window,
      "type",
      Map.get(lineage, "source_window_type"),
      "must match lineage source_window_type"
    )
    |> expect_field_equals(
      path <> ".source_window",
      source_window,
      "scenario_id",
      Map.get(lineage, "scenario_id"),
      "must match lineage scenario_id"
    )
    |> expect_optional_number(path <> ".source_window", source_window, "starts_at_s")
    |> expect_optional_number(path <> ".source_window", source_window, "ends_at_s")
    |> expect_optional_number(path <> ".source_window", source_window, "duration_s")
    |> ScopedContextFieldContracts.validate(
      path <> ".source_window",
      source_window
    )
  end

  defp validate_source_window_lineage_source_window_context(issues, path, %{
         "source_window" => source_window
       })
       when not is_nil(source_window) do
    [error(path <> ".source_window", "must be an object") | issues]
  end

  defp validate_source_window_lineage_source_window_context(issues, _path, _lineage),
    do: issues

  defp validate_source_window(issues, path, source_window) do
    issues
    |> validate_stable_ids(path, source_window, [
      "id",
      "scenario_id",
      "target_id",
      "ground_station_id"
    ])
    |> expect_optional_type(path, source_window, "type", :binary)
    |> expect_optional_number(path, source_window, "starts_at_s")
    |> expect_optional_number(path, source_window, "ends_at_s")
    |> expect_optional_number(path, source_window, "duration_s")
    |> expect_optional_number(path, source_window, "max_elevation_deg")
    |> expect_optional_number(path, source_window, "minimum_elevation_deg")
    |> expect_optional_type(path, source_window, "event_timing_policy", :binary)
    |> expect_optional_type(path, source_window, "event_detector", :binary)
    |> expect_optional_number(path, source_window, "event_time_tolerance_s")
    |> expect_optional_number(path, source_window, "max_sample_step_s")
    |> expect_optional_type(path, source_window, "confidence", :binary)
    |> ScopedContextFieldContracts.validate(path, source_window)
  end
end
