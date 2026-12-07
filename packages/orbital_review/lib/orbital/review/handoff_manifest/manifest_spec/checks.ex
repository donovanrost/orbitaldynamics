defmodule Orbital.Review.HandoffManifest.ManifestSpec.Checks do
  @moduledoc """
  Checks of `scheduler_handoff_manifest.v2` beyond the shapes `HandoffManifest.ManifestSpec`
  derives: authority boundary, manifest counts and every handoff row.
  """

  alias Orbital.Review.HandoffManifest.ManifestSpec.Contracts, as: ManifestContracts
  alias Orbital.Review.HandoffManifest.RowCheck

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

  def validate_manifest(issues, path, manifest),
    do: ManifestContracts.validate(issues, path, manifest)

  @doc """
  Row checks: the authority boundary of the row, then the checks of every `RowCheck` module
  registered by a loaded package (resolved once per manifest by the caller).
  """
  def validate_row(issues, path, row, row_checks \\ RowCheck.registered()) do
    issues
    |> Orbital.Governance.AuthorityContext.ContextSpec.Checks.validate_scheduler_handoff_row_boundary(
      path,
      row
    )
    |> then(fn issues ->
      Enum.reduce(row_checks, issues, fn module, acc -> module.validate_row(acc, path, row) end)
    end)
  end

  defp manifest_required_fields do
    Orbital.Review.HandoffManifest.ManifestSpec.contracts()
    |> Map.fetch!(@scheduler_handoff_manifest)
    |> Map.fetch!("required_fields")
  end
end
