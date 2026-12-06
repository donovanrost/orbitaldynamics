defmodule Orbital.Replanning.HandoffManifest.ManifestSpec.Checks do
  @moduledoc """
  Checks of `scheduler_handoff_manifest.v2` beyond the shapes `HandoffManifest.ManifestSpec`
  derives: authority boundary, manifest counts and every handoff row.
  """

  alias Orbital.Review.Contracts.SchedulerHandoffManifestContracts
  alias Orbital.Replanning.Contracts.SchedulerHandoffRowContracts

  alias Orbital.Artifact.PrimitiveValidation

  @scheduler_handoff_manifest "scheduler_handoff_manifest.v2"

  def validate_manifest_artifact(issues, path, manifest) do
    {issues, manifest} =
      Orbital.Artifact.CollectionValidation.sanitize_list_field(
        issues,
        path,
        manifest,
        "rows"
      )

    issues
    |> PrimitiveValidation.require_fields(path, manifest, manifest_required_fields())
    |> validate_manifest_semantics(path, manifest)
  end

  @doc """
  The checks of `scheduler_handoff_manifest.v2` that `HandoffManifest.ManifestSpec` does not derive
  (required fields and the field types are declared by the spec).
  """
  def validate_manifest_semantics(issues, path, manifest) do
    issues
    |> Orbital.Governance.AuthorityContext.ContextSpec.Checks.validate_scheduler_handoff_manifest_boundary(
      path,
      manifest
    )
    |> validate_manifest(path, manifest)
  end

  def validate_manifest(issues, path, manifest) do
    SchedulerHandoffManifestContracts.validate(
      issues,
      path,
      manifest,
      Orbital.Review.HandoffManifest.capabilities().supported_sources,
      Orbital.Review.HandoffManifest.model_limits(),
      Orbital.Review.HandoffManifest.manifest_scalar_count_fields(),
      &validate_row/3,
      &Orbital.Review.Contracts.ContactAllocationHandoffContracts.validate_expiration_summary/3,
      &Orbital.Review.Contracts.SuppressionHandoffContracts.validate_duplicate_groups/3
    )
  end

  def validate_row(issues, path, row) do
    capability = Orbital.Review.HandoffManifest.capability()

    issues
    |> Orbital.Governance.AuthorityContext.ContextSpec.Checks.validate_scheduler_handoff_row_boundary(
      path,
      row
    )
    |> SchedulerHandoffRowContracts.validate_import_station_and_target_fields(
      path,
      row,
      capability
    )
    |> SchedulerHandoffRowContracts.validate_source_context_fields(path, row)
    |> SchedulerHandoffRowContracts.validate_handoff_and_timeline_source_fields(
      path,
      row
    )
  end

  defp manifest_required_fields do
    Orbital.Replanning.HandoffManifest.ManifestSpec.contracts()
    |> Map.fetch!(@scheduler_handoff_manifest)
    |> Map.fetch!("required_fields")
  end
end
