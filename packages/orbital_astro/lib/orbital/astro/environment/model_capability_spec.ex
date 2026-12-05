defmodule Orbital.Astro.Environment.ModelCapabilitySpec do
  @moduledoc """
  Contract of `environment_model_capability.v1`: one declared environment model
  (`Orbital.Astro.Environment.model_capabilities/0`).

  The semantic check defers to `Orbital.Astro.Environment.validate_capability/1`, which owns
  the rules that tie the record to the declared model (known limits, trust boundary).
  """

  use Orbital.Artifact.Spec,
    contract: "environment_model_capability.v1",
    family: "environment_model_capability",
    version: 1,
    nested_contracts: [],
    schema_keywords: {Orbital.Astro.Environment.KnownLimitConditions, :model_keywords, []}

  import Orbital.Artifact.PrimitiveValidation, only: [error: 2]

  alias Orbital.Astro.Environment

  field :id, :stable_id, required: true
  schema_contract_field()
  field :category, :string, required: true
  field :model, :string, required: true
  field :source, :string, required: true

  field :validation_level,
        enum({Orbital.Assurance.ModelValidation, :capabilities, [], :validation_levels}),
        required: true

  field :time_span, :string, required: true
  field :supported_bodies, list_of(:string), required: true
  field :network_access, :boolean, required: true
  field :parameters, :map, required: true
  field :known_limits, list_of(:string), required: true
  field :coordinate_frame, :string
  field :interpolation, :string

  def semantic_checks(record, path) do
    case Environment.validate_capability(record) do
      :ok ->
        []

      {:error, {:missing_trust_boundary, "network_access"}} ->
        [
          error(
            path <> ".trust_boundary",
            "is required when environment model network_access is true"
          )
        ]

      {:error, {:invalid_field, "known_limits"}} ->
        [error(path <> ".known_limits", "must match Environment.model_capabilities known limits")]

      {:error, {:invalid_field, field}} ->
        [error(path <> ".#{field}", "is invalid")]

      {:error, reason} ->
        [error(path, "invalid environment model capability: #{inspect(reason)}")]
    end
  end
end
