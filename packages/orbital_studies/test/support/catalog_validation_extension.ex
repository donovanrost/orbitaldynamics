defmodule Orbital.Studies.TestSupport.CatalogValidationExtension do
  @moduledoc """
  Test-only result-artifact extension: validates against the contract catalogue that is loaded
  with this package. In a distribution the campaign package registers the full extension.
  """

  @behaviour Orbital.Studies.ResultArtifact.Extension

  @impl true
  def validate_artifact(artifact, opts), do: Orbital.Artifact.Catalog.validate(artifact, opts)
end
