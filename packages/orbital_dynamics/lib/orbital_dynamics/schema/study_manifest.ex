defmodule OrbitalDynamics.Schema.StudyManifest do
  @moduledoc """
  JSON Schema export and field reference for `study_manifest.v2`.

  The schema is structural. `Orbital.Studies.Manifest.from_map/1` and the
  manifest lint task remain the executable semantic validators.
  """

  alias Orbital.Artifact.SafeOutput
  alias OrbitalDynamics.Schema
  alias Orbital.Studies.Manifest.FieldReference
  alias OrbitalDynamics.Schema.StudyManifest.SchemaDocument
  alias Orbital.Studies.Manifest

  @doc "Exports the accepted study manifest shape as a JSON Schema document."
  def json_schema, do: SchemaDocument.build(Manifest.schema_parameters())

  @doc "Writes the study manifest JSON Schema document to `path`."
  def write_json_schema!(path) when is_binary(path) do
    json = json_schema() |> :json.encode() |> IO.iodata_to_binary()
    SafeOutput.write!(path, json <> "\n")
  end

  @doc """
  Returns a compact JSON-serializable manifest field reference.

  The reference is derived from the exported JSON Schema so CLI docs and
  integration tooling do not need to maintain a separate field list.
  """
  def field_reference do
    parameters = Manifest.schema_parameters()

    FieldReference.build(json_schema(), %{
      schema_contract: parameters.json_schema_contract,
      schema_version: parameters.schema_version,
      compatibility_policy: Schema.compatibility_policy(),
      identity_policy: Schema.identity_policy(),
      supported: Manifest.supported_inputs()
    })
  end
end
