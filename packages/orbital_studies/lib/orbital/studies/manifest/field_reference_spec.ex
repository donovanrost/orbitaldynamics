defmodule Orbital.Studies.Manifest.FieldReferenceSpec do
  @moduledoc """
  Contract of `manifest_field_reference.v1` (`Orbital.Studies.Manifest.FieldReference`):
  the flat reference of every `study_manifest.v3` field.

  Shapes are derived. The row-integrity, top-level-required and supported-vocabulary checks
  are in `FieldReferenceSpec.Checks` (the former bridge to the
  hand-written validator).
  """

  use Orbital.Artifact.Spec,
    contract: "manifest_field_reference.v1",
    revision: 2,
    family: "manifest_field_reference",
    version: 1,
    nested_contracts: []

  # The reference names the manifest contract it documents, not its own contract.
  field :schema_contract, :string,
    required: true,
    schema: %{"enum" => ["study_manifest.v2", "study_manifest.v3"]}

  field :reference_mode, :string, required: true, const: "study_manifest_schema_field_reference"
  schema_version_field()
  field :field_count, :integer, required: true, min: 0

  field :fields, list_of(:object), required: true do
    field :path, :string, required: true, min: 1
    field :parent_path, :string, required: true, min: 1
    field :section, :string, required: true, min: 1

    field :type, :json_term,
      required: true,
      schema: %{
        "oneOf" => [
          %{"minLength" => 1, "type" => "string"},
          %{"items" => %{"minLength" => 1, "type" => "string"}, "type" => "array"}
        ]
      }

    field :required, :boolean, required: true
    field :array_item, :boolean, required: true
    field :additional_properties_type, :string, min: 1
    field :const, :json_term
    field :description, :string
    field :enum, list_of(:json_term)
    field :max_items, :integer, min: 0
    field :maximum, :number
    field :min_items, :integer, min: 0
    field :minimum, :number
    field :nested_contracts, list_of(:string)
    field :required_alternatives, list_of(list_of(:string))
    field :required_children, list_of(:string)
    field :schema_contract_ref, :string, min: 1
    field :stable_id_pattern, :string, min: 1
    field :trust_boundary_sources, list_of(:string)
  end

  field :top_level_required, list_of(:string), required: true
  field :activation_sections, list_of(:string), required: true

  field :supported, :object, required: true, closed: true do
    field :lint_error_codes, list_of(:string), required: true
    field :outputs, list_of(:string), required: true
    field :propagators, list_of(:string), required: true
    field :search_objectives, list_of(:string), required: true
  end

  field :lint_command, :string, required: true
  field :schema_export_command, :string, required: true
  field :compatibility_policy_version, :integer
  field :identity_policy_version, :integer
  field :identity_policy, :map

  def semantic_checks(artifact, path),
    do: Orbital.Studies.Manifest.FieldReferenceSpec.Checks.validate([], path, artifact)
end
