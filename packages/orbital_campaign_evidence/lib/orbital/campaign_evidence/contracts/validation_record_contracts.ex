defmodule Orbital.CampaignEvidence.Contracts.ValidationRecordContracts do
  @moduledoc false

  alias Orbital.Artifact.Catalog

  # `validation_record.v1` is spec-backed (`Orbital.Assurance.ModelValidation.RecordSpec`); an
  # embedded record may omit `schema_contract`. Kept for candidate_refresh (C6 removes it).
  def validate_embedded(issues, path, record) when is_map(record) do
    Catalog.validate_embedded(
      issues,
      path,
      "validation_record.v1",
      Map.put_new(record, "schema_contract", "validation_record.v1")
    )
  end

  def validate_embedded(issues, path, _record),
    do: [Orbital.Artifact.PrimitiveValidation.error(path, "must be an object") | issues]
end
