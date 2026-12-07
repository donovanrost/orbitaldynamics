defmodule Orbital.Studies.ArtifactCatalog do
  @moduledoc """
  Artifact catalogue of orbital_studies: the contract modules this package owns.

  Registered under `:artifact_catalogs` in the package's `mix.exs`; see
  `Orbital.Artifact.Catalog`.
  """

  @behaviour Orbital.Artifact.Catalog

  @impl true
  def contract_modules do
    [
      Orbital.Studies.CheckpointSpec,
      Orbital.Studies.Manifest.LintReportSpec,
      Orbital.Studies.Manifest.FieldReferenceSpec,
      Orbital.Studies.ResultArtifact.MonteCarloReproducibilityReportSpec,
      Orbital.Studies.ResultArtifact.Spec
    ]
  end

  @doc """
  Recognises study results (`result_artifact.v2`), the `execution_report` wrapper of a study
  result, and the manifest field reference by its reference mode; anything else passes.
  """
  @impl true
  def infer(artifact, opts) when is_map(artifact) do
    explicit = Keyword.get(opts, :contract) || Keyword.get(opts, :schema_contract)

    case artifact do
      _ when explicit == "result_artifact.v2" ->
        :pass

      %{"schema_version" => 2, "study_id" => _, "execution_report" => %{}}
      when is_nil(explicit) ->
        {:ok, "result_artifact.v2", artifact}

      %{"execution_report" => %{} = report} ->
        {:ok, explicit || "execution_report.v1", report}

      %{"reference_mode" => "study_manifest_schema_field_reference", "fields" => fields}
      when is_nil(explicit) and is_list(fields) ->
        {:ok, "manifest_field_reference.v1", artifact}

      _ ->
        :pass
    end
  end

  def infer(_artifact, _opts), do: :pass
end
