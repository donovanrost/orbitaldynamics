defmodule Orbital.ReplanningEvidence.Contracts.ValidationArtifactValidation do
  @moduledoc false

  import Orbital.Artifact.PrimitiveValidation, only: [error: 2]

  alias Orbital.Artifact.Catalog
  alias Orbital.Artifact.CollectionValidation

  # `model_acceptance_report.v1`, `validation_safety_case_summary.v2` and `validation_record.v1`
  # are spec-backed (orbital_assurance); embedded copies resolve through the catalogue.
  def validate_optional_model_acceptance_report(issues, _path, nil), do: issues

  def validate_optional_model_acceptance_report(issues, path, %{} = report),
    do: Catalog.validate_embedded(issues, path, "model_acceptance_report.v1", report)

  def validate_optional_model_acceptance_report(issues, path, _report),
    do: [error(path, "must be an object") | issues]

  def validate_optional_safety_case_summary(issues, _path, nil), do: issues

  def validate_optional_safety_case_summary(issues, path, %{} = summary),
    do: Catalog.validate_embedded(issues, path, "validation_safety_case_summary.v2", summary)

  def validate_optional_safety_case_summary(issues, path, _summary),
    do: [error(path, "must be an object") | issues]

  def validate_optional_validation_records(issues, path, records) do
    CollectionValidation.validate_optional_rows(
      issues,
      path,
      records,
      &validate_embedded_record/3
    )
  end

  # Embedded records may omit `schema_contract`; the spec requires it as a standalone artifact.
  defp validate_embedded_record(issues, path, record) when is_map(record),
    do:
      Catalog.validate_embedded(
        issues,
        path,
        "validation_record.v1",
        Map.put_new(record, "schema_contract", "validation_record.v1")
      )

  defp validate_embedded_record(issues, path, _record),
    do: [error(path, "must be an object") | issues]
end
