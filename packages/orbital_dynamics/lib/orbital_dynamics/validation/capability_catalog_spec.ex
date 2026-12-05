defmodule OrbitalDynamics.Validation.CapabilityCatalogSpec do
  @moduledoc """
  Contract of `capability_catalog.v1`, the public capability catalogue produced by
  `OrbitalDynamics.capability_catalog_artifact/0`.

  The semantic checks tie the advertised schema section to the contracts the artifact
  catalogues actually register.
  """

  use Orbital.Artifact.Spec,
    contract: "capability_catalog.v1",
    family: "capability_catalog",
    version: 1,
    nested_contracts: []

  import Orbital.Artifact.PrimitiveValidation, only: [error: 2, expect_field_equals: 6]

  alias Orbital.Artifact.Catalog

  schema_contract_field()
  schema_version_field()
  field :model, :string, required: true, const: "public_capability_catalog"
  field :analysis, :map, required: true
  field :planning, :map, required: true
  field :operations, :map, required: true
  field :environment, :map, required: true
  field :constraints, :map, required: true

  field :validation, :object, required: true do
    field :schema, :object, required: true do
      field :artifact_contracts, list_of(:string), required: true
      field :artifact_contract_count, :integer, required: true
      field :compatibility_policy_version, :integer, required: true
      field :identity_policy_version, :integer, required: true
      field :known_limits, :list, required: true
    end
  end

  field :reporting, :map, required: true

  def semantic_checks(artifact, path) do
    schema = artifact["validation"]["schema"]
    schema_path = path <> ".validation.schema"
    names = schema["artifact_contracts"]
    registered = Catalog.contracts() |> Map.keys() |> Enum.sort()

    unknown =
      for {name, index} <- Enum.with_index(names),
          not Map.has_key?(Catalog.contracts(), name),
          do:
            error(
              "#{schema_path}.artifact_contracts[#{index}]",
              "must be a known executable contract"
            )

    expect_field_equals(
      [],
      schema_path,
      schema,
      "artifact_contract_count",
      length(names),
      "must equal #{length(names)}"
    )
    |> Kernel.++(unknown)
    |> expect_field_equals(
      schema_path,
      schema,
      "artifact_contracts",
      registered,
      "must match executable contract registry"
    )
  end
end
