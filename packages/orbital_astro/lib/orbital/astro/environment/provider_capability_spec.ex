defmodule Orbital.Astro.Environment.ProviderCapabilitySpec do
  @moduledoc """
  Contract of `environment_provider_capability.v1`: one environment provider
  (`Orbital.Astro.Environment.provider_capabilities/0`).

  The semantic checks defer to `Orbital.Astro.Environment.validate_provider_capability/1` and
  require the coverage window to be ordered.
  """

  use Orbital.Artifact.Spec,
    contract: "environment_provider_capability.v1",
    family: "environment_provider_capability",
    version: 1,
    revision: 2,
    nested_contracts: [],
    schema_keywords: {Orbital.Astro.Environment.KnownLimitConditions, :provider_keywords, []}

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

  field :coverage, :map, required: true
  field :interpolation, :string, required: true
  field :supported_bodies, list_of(:string), required: true
  field :network_access, :boolean, required: true
  field :known_limits, list_of(:string), required: true
  field :outputs, list_of(:string)
  field :parameters, :map, schema: %{"additionalProperties" => true}
  field :trust_boundary, :string
  field :provenance, :map, schema: %{"additionalProperties" => true}

  def semantic_checks(record, path) do
    path
    |> provider_issues(record)
    |> Kernel.++(coverage_issues(path <> ".coverage", record["coverage"]))
  end

  defp provider_issues(path, record) do
    case Environment.validate_provider_capability(record) do
      :ok ->
        []

      {:error, {:missing_trust_boundary, "network_access"}} ->
        [
          error(
            path <> ".trust_boundary",
            "is required when environment provider network_access is true"
          )
        ]

      {:error, {:invalid_field, "known_limits"}} ->
        [
          error(
            path <> ".known_limits",
            "must match Environment.provider_capabilities known limits"
          )
        ]

      {:error, {:invalid_field, field}} ->
        [error(path <> ".#{field}", "is invalid")]

      {:error, reason} ->
        [error(path, "invalid environment provider capability: #{inspect(reason)}")]
    end
  end

  defp coverage_issues(path, %{"starts_at_s" => starts, "ends_at_s" => ends})
       when is_number(starts) and is_number(ends) and ends < starts,
       do: [error(path <> ".ends_at_s", "must be greater than or equal to starts_at_s")]

  defp coverage_issues(path, %{} = coverage) do
    for field <- ["starts_at_s", "ends_at_s"],
        value = Map.get(coverage, field),
        value not in [nil, :null],
        not is_number(value),
        do: error("#{path}.#{field}", "must be a number")
  end
end
