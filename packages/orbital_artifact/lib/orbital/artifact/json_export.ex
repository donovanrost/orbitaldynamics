defmodule Orbital.Artifact.JsonExport do
  @moduledoc """
  Exports contract JSON Schemas, singly, as a bundle, or as one file per contract.

  The bundle identity (`:bundle_id`, `:bundle_title`, `:bundle_contract`) is supplied by the
  caller, so the exporter carries no catalogue-specific names.
  """

  def bundle(contracts, opts, schema_fun) when is_map(contracts) and is_function(schema_fun, 1) do
    json_schema_draft = Keyword.fetch!(opts, :json_schema_draft)
    compatibility_policy = Keyword.fetch!(opts, :compatibility_policy)
    identity_policy = Keyword.fetch!(opts, :identity_policy)
    bundle_id = Keyword.fetch!(opts, :bundle_id)
    bundle_title = Keyword.fetch!(opts, :bundle_title)
    bundle_contract = Keyword.fetch!(opts, :bundle_contract)

    schemas =
      contracts
      |> Map.keys()
      |> Enum.sort()
      |> Map.new(fn name ->
        {:ok, schema} = schema_fun.(name)
        {name, schema}
      end)

    %{
      "$schema" => json_schema_draft,
      "$id" => bundle_id,
      "title" => bundle_title,
      "schema_contract" => bundle_contract,
      "schema_count" => map_size(schemas),
      "compatibility_policy" => compatibility_policy,
      "identity_policy" => identity_policy,
      "schemas" => schemas
    }
  end

  def write_schema!(name, path, schema_fun)
      when is_binary(name) and is_binary(path) and is_function(schema_fun, 1) do
    {:ok, schema} = schema_fun.(name)
    write_json!(schema, path)
  end

  def write_bundle!(bundle, path) when is_map(bundle) and is_binary(path) do
    write_json!(bundle, path)
  end

  def write_files!(contracts, directory, schema_fun)
      when is_map(contracts) and is_binary(directory) and is_function(schema_fun, 1) do
    contracts
    |> Map.keys()
    |> Enum.sort()
    |> Enum.map(fn name ->
      write_schema!(name, Path.join(directory, "#{name}.schema.json"), schema_fun)
    end)
  end

  defp write_json!(artifact, path) do
    json =
      artifact
      |> :json.encode()
      |> IO.iodata_to_binary()

    Orbital.Artifact.SafeOutput.write!(path, json <> "\n")
  end

  @doc """
  Exports a registered contract as a JSON Schema document (top-level compatibility export), or
  `:error` for an unknown name. The document carries the generic compatibility and identity
  policies, including the generated-id scopes registered by the loaded packages
  (`Orbital.Artifact.ExportPolicy.generated_id_scopes/0`); a package that publishes more (its own
  id base) builds its own document from `Orbital.Artifact.Catalog.fetch/1` and `Orbital.Artifact.Spec.JsonSchema.document/2`.
  """
  @spec json_schema(term(), keyword()) :: {:ok, map()} | :error
  def json_schema(name, opts \\ []) do
    with {:ok, _owner, %{"spec_module" => module}} <- Orbital.Artifact.Catalog.fetch(name) do
      defaults = [
        json_schema_draft: "https://json-schema.org/draft/2020-12/schema",
        id_base: "https://orbital-dynamics.local/schemas/",
        title_prefix: "OrbitalDynamics ",
        compatibility_policy: Orbital.Artifact.ExportPolicy.compatibility_policy(),
        identity_policy:
          Orbital.Artifact.ExportPolicy.identity_policy(
            Orbital.Artifact.StableIdValidation.pattern(),
            Orbital.Artifact.ExportPolicy.generated_id_scopes()
          )
      ]

      {:ok,
       Orbital.Artifact.Spec.JsonSchema.document(module.__spec__(), Keyword.merge(defaults, opts))}
    end
  end
end
