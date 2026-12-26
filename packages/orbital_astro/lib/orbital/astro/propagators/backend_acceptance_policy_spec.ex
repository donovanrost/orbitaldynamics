defmodule Orbital.Astro.Propagators.BackendAcceptancePolicySpec do
  @moduledoc """
  Contract of `backend_acceptance_policy.v1` (`Orbital.Astro.Propagators.BackendAcceptancePolicy`).

  The semantic checks tie the reference backend and the implementation tier map to the
  declared acceptance tiers and to valid backend implementation identifiers.
  """

  use Orbital.Artifact.Spec,
    contract: "backend_acceptance_policy.v1",
    family: "backend_acceptance_policy",
    version: 1,
    nested_contracts: ["validation_tolerance_policy.v1"]

  import Orbital.Artifact.PrimitiveValidation, only: [error: 2]

  alias Orbital.Astro.Propagators.ImplementationKey

  schema_contract_field()

  field :reference_backend, :object, required: true do
    field :tier, :string, required: true
    field :implementations, list_of(:stable_id), required: true
    field :validation_basis, list_of(:string)
  end

  field :acceptance_tiers, :map, required: true

  field :implementation_tiers, :map,
    required: true,
    schema: %{
      "additionalProperties" => %{"type" => "string"},
      "propertyNames" => %{"pattern" => Orbital.Artifact.StableIdValidation.pattern()},
      "type" => "object"
    }

  field :comparison_requirements, :map, required: true
  field :benchmark_reference_cases, :list, required: true
  field :known_limits, :list, required: true

  def semantic_checks(policy, path) do
    tier_names = Map.keys(policy["acceptance_tiers"])
    implementation_tiers = policy["implementation_tiers"]
    reference = policy["reference_backend"]

    comparison_check(path, policy["comparison_requirements"]) ++
      reference_checks(path <> ".reference_backend", reference, implementation_tiers, tier_names) ++
      implementation_tier_checks(
        path <> ".implementation_tiers",
        implementation_tiers,
        tier_names
      )
  end

  defp comparison_check(path, requirements) do
    if requirements["numeric_tolerance_policy"] == "validation_tolerance_policy.v1",
      do: [],
      else: [
        error(
          path <> ".comparison_requirements.numeric_tolerance_policy",
          "must equal \"validation_tolerance_policy.v1\""
        )
      ]
  end

  defp reference_checks(path, reference, implementation_tiers, tier_names) do
    tier = reference["tier"]

    tier_issues =
      if tier_names != [] and tier not in tier_names,
        do: [error(path <> ".tier", "must reference acceptance_tiers")],
        else: []

    implementation_issues =
      reference["implementations"]
      |> Enum.with_index()
      |> Enum.flat_map(fn {implementation, index} ->
        implementation_path = "#{path}.implementations[#{index}]"

        cond do
          not ImplementationKey.valid?(implementation) ->
            [
              error(
                implementation_path,
                "must be a valid backend implementation machine identifier"
              )
            ]

          Map.get(implementation_tiers, implementation) == tier ->
            []

          true ->
            [error(implementation_path, "must be assigned to the reference backend tier")]
        end
      end)

    tier_issues ++ implementation_issues
  end

  defp implementation_tier_checks(path, implementation_tiers, tier_names) do
    Enum.flat_map(implementation_tiers, fn {implementation, tier} ->
      cond do
        not ImplementationKey.valid?(implementation) ->
          [
            error(
              path,
              "implementation names must be valid backend implementation machine identifiers"
            )
          ]

        not is_binary(tier) ->
          [error("#{path}.#{implementation}", "must be a string")]

        tier_names != [] and tier not in tier_names ->
          [error("#{path}.#{implementation}", "must reference acceptance_tiers")]

        true ->
          []
      end
    end)
  end
end
