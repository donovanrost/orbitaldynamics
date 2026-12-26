defmodule Orbital.Review.HandoffManifest.ManifestSpec.Contracts do
  @moduledoc false

  import Orbital.Artifact.CollectionValidation, only: [validate_rows: 4]

  import Orbital.Artifact.PrimitiveValidation,
    only: [
      error: 2,
      expect_equal: 5,
      expect_field_equals: 6,
      expect_non_negative_integer: 4,
      expect_optional_one_of: 5,
      expect_optional_type: 5,
      expect_type: 5,
      validate_non_negative_integer_count_map: 3,
      validate_optional_exact_model_limits: 5,
      validate_string_list_items: 4
    ]

  import Orbital.Artifact.StableIdValidation,
    only: [validate_optional_stable_id_list: 4, validate_stable_ids: 4]

  alias Orbital.Review.Contracts.{
    ContactAllocationHandoffContracts,
    QualityGateHandoffContracts,
    SuppressionHandoffContracts
  }

  @optional_count_maps [
    "import_action_counts",
    "import_status_counts",
    "scheduler_handoff_status_counts",
    "source_review_type_counts",
    "source_review_action_counts",
    "source_review_queue_counts",
    "calendar_entry_trust_boundary_status_counts",
    "station_reservation_match_status_counts",
    "station_reservation_status_counts",
    "station_reserved_by_counts"
  ]

  @assumption_expectations [
    {"execution_boundary", "artifact_only_no_scheduler_api_writes"},
    {"authorization_boundary", "operator_review_or_scheduler_adapter_must_authorize_import"}
  ]

  def validate(issues, path, manifest) do
    supported_sources = Orbital.Review.HandoffManifest.Capability.source_labels()
    model_limits = Orbital.Review.HandoffManifest.model_limits()
    scalar_fields = Orbital.Review.HandoffManifest.manifest_scalar_count_fields()
    rows = Map.get(manifest, "rows", [])

    issues
    |> expect_equal(path, manifest, "schema_contract", "scheduler_handoff_manifest.v2")
    |> expect_equal(path, manifest, "model", "artifact_only_scheduler_handoff_manifest")
    |> validate_stable_ids(path, manifest, ["manifest_id", "source_artifact_id"])
    |> validate_scalar_counts(path, manifest, scalar_fields)
    |> validate_optional_count_map_types(path, manifest)
    |> expect_optional_type(path, manifest, "station_reservation_ids", :list)
    |> validate_optional_stable_id_list(path, manifest, "station_reservation_ids")
    |> expect_optional_type(path, manifest, "station_pressure_contact_ids", :list)
    |> validate_optional_stable_id_list(path, manifest, "station_pressure_contact_ids")
    |> ContactAllocationHandoffContracts.validate_station_pressure_identity_summary(
      path,
      manifest
    )
    |> expect_optional_type(path, manifest, "station_reserved_bys", :list)
    |> validate_string_list_items(path, manifest, "station_reserved_bys")
    |> expect_optional_type(path, manifest, "station_reservation_statuses", :list)
    |> validate_string_list_items(path, manifest, "station_reservation_statuses")
    |> ContactAllocationHandoffContracts.validate_expiration_summary(path, manifest)
    |> QualityGateHandoffContracts.validate_summary(path, manifest)
    |> expect_optional_type(path, manifest, "model_limits", :list)
    |> validate_string_list_items(path, manifest, "model_limits")
    |> validate_optional_exact_model_limits(
      path,
      manifest,
      model_limits,
      "must match scheduler handoff manifest model limits"
    )
    |> validate_assumptions(path, manifest)
    |> expect_type(path, manifest, "rows", :list)
    |> validate_rows(path <> ".rows", rows, row_validator())
    |> SuppressionHandoffContracts.validate_duplicate_groups(path, rows)
    |> validate_count_maps(path, manifest)
    |> validate_derived_counts(path, manifest, rows)
    |> expect_optional_one_of(
      path,
      manifest,
      "source_artifact_type",
      supported_sources
    )
  end

  # The registered row checks are resolved once per manifest, not once per row.
  defp row_validator do
    row_checks = Orbital.Review.HandoffManifest.RowCheck.registered()

    fn issues, path, row ->
      Orbital.Review.HandoffManifest.ManifestSpec.Checks.validate_row(
        issues,
        path,
        row,
        row_checks
      )
    end
  end

  defp validate_scalar_counts(issues, path, manifest, scalar_fields) do
    Enum.reduce(scalar_fields, issues, fn field, acc ->
      expect_non_negative_integer(acc, path, manifest, field)
    end)
  end

  defp validate_optional_count_map_types(issues, path, manifest) do
    Enum.reduce(@optional_count_maps, issues, fn field, acc ->
      expect_optional_type(acc, path, manifest, field, :map)
    end)
  end

  defp validate_assumptions(issues, path, manifest) do
    case Map.get(manifest, "assumptions") do
      %{} = assumptions ->
        Enum.reduce(@assumption_expectations, issues, fn {field, expected}, acc ->
          if Map.has_key?(assumptions, field) and Map.get(assumptions, field) != expected do
            [
              error("#{path}.assumptions.#{field}", "must equal #{inspect(expected)}")
              | acc
            ]
          else
            acc
          end
        end)

      _assumptions ->
        issues
    end
  end

  defp validate_count_maps(issues, path, manifest) do
    Enum.reduce(@optional_count_maps, issues, fn field, acc ->
      validate_non_negative_integer_count_map(
        acc,
        path <> ".#{field}",
        Map.get(manifest, field)
      )
    end)
  end

  defp validate_derived_counts(issues, path, manifest, rows) do
    {count, actions, statuses, handoffs, types, reviews, queues} =
      Enum.reduce(rows, {0, %{}, %{}, %{}, %{}, %{}, %{}}, &count_row/2)

    issues
    |> expect_field_equals(
      path,
      manifest,
      "row_count",
      count
    )
    |> expect_field_equals(
      path,
      manifest,
      "ready_count",
      Map.get(statuses, "ready_for_import", 0)
    )
    |> expect_field_equals(
      path,
      manifest,
      "review_required_count",
      Map.get(statuses, "review_required_before_import", 0)
    )
    |> expect_field_equals(
      path,
      manifest,
      "blocked_count",
      Map.get(statuses, "blocked_missing_scheduler_handoff", 0)
    )
    |> expect_field_equals(
      path,
      manifest,
      "missing_import_count",
      Map.get(handoffs, "missing", 0)
    )
    |> expect_field_equals(
      path,
      manifest,
      "import_action_counts",
      actions,
      "must equal row-derived import_action_counts"
    )
    |> expect_field_equals(
      path,
      manifest,
      "import_status_counts",
      statuses,
      "must equal row-derived import_status_counts"
    )
    |> expect_field_equals(
      path,
      manifest,
      "scheduler_handoff_status_counts",
      handoffs,
      "must equal row-derived scheduler_handoff_status_counts"
    )
    |> expect_field_equals(
      path,
      manifest,
      "source_review_type_counts",
      types,
      "must equal row-derived source_review_type_counts"
    )
    |> expect_field_equals(
      path,
      manifest,
      "source_review_action_counts",
      reviews,
      "must equal row-derived source_review_action_counts"
    )
    |> expect_field_equals(
      path,
      manifest,
      "source_review_queue_counts",
      queues,
      "must equal row-derived source_review_queue_counts"
    )
  end

  # Invalid entries still contribute to row_count. Only maps contribute
  # to field frequencies, and only nil is absent.
  defp count_row(row, {n, actions, statuses, handoffs, types, reviews, queues})
       when is_map(row) do
    {n + 1, bump(actions, row["import_action"]), bump(statuses, row["import_status"]),
     bump(handoffs, row["scheduler_handoff_status"]), bump(types, row["source_review_type"]),
     bump(reviews, row["source_review_action"]), bump(queues, row["source_review_queue_key"])}
  end

  defp count_row(_, counts), do: put_elem(counts, 0, elem(counts, 0) + 1)

  defp bump(counts, nil), do: counts
  defp bump(counts, value), do: Map.update(counts, value, 1, &(&1 + 1))

  defp expect_field_equals(issues, path, map, field, nil),
    do: expect_field_equals(issues, path, map, field, nil, nil)

  defp expect_field_equals(issues, path, map, field, expected),
    do: expect_field_equals(issues, path, map, field, expected, "must equal #{expected}")
end
