defmodule Orbital.Assurance.ModelValidation.RecordSpec do
  @moduledoc """
  Contract of `validation_record.v1`: the evidence record of one validated model
  implementation (`Orbital.Assurance.ModelValidation.record/1`).

  Registered ids must carry the registered claim. The exported schema enforces
  this through lazily built `allOf` conditions.
  """

  use Orbital.Artifact.Spec,
    contract: "validation_record.v1",
    family: "validation_record",
    version: 1,
    nested_contracts: [],
    schema_keywords: {Orbital.Assurance.ModelValidation.RecordConditions, :keywords, []}

  import Orbital.Artifact.PrimitiveValidation, only: [error: 2]

  alias Orbital.Assurance.ModelValidation

  schema_contract_field()
  field :id, :stable_id, required: true
  field :model, :string, required: true
  field :implementation, :string, required: true

  field :validation_level, enum({ModelValidation, :capabilities, [], :validation_levels}),
    required: true

  field :covered_regime, :string, required: true

  field :datasets, list_of({:object, [], closed: true}), required: true do
    field :ref, :string, required: true, pattern: Orbital.Artifact.Patterns.dataset_ref()
    field :version, :string, required: true, min: 1
  end

  field :input_roles, list_of(:stable_id)
  field :evidence, list_of(:string), required: true
  field :known_limits, list_of(:string), required: true
  field :tolerances, :map, required: true, schema: %{"additionalProperties" => true}

  field :refines, :stable_id

  field :scope, :object, closed: true do
    field :regions, list_of({:object, [], closed: true}), required: true, min: 1 do
      field :id, :stable_id, required: true
      field :parameters, :map, required: true, schema: %{"minProperties" => 1}
      field :tolerances, :map, required: true, schema: %{"minProperties" => 1}

      field :evidence, list_of({:object, [], closed: true}), required: true, min: 1 do
        field :source, :stable_id, required: true
        field :case, :stable_id, required: true
      end
    end
  end

  def semantic_checks(record, path) do
    registry = ModelValidation.registry()

    []
    |> tolerance_checks(path <> ".tolerances", record["tolerances"])
    |> scope_checks(path, record, registry)
    |> registry_checks(path, record, registry)
  end

  defp tolerance_checks(issues, path, tolerances) do
    Enum.reduce(tolerances, issues, fn {field, value}, acc ->
      if (is_number(value) and value >= 0.0) or is_binary(value) do
        acc
      else
        [error("#{path}.#{field}", "must be a non-negative number or string") | acc]
      end
    end)
  end

  defp valid_parent?(%{"refines" => base, "implementation" => impl} = record, registry) do
    case Map.fetch(registry, base) do
      {:ok, %{"implementation" => ^impl} = parent} ->
        parent["refines"] == nil and base != record["id"] and
          parent["input_roles"] == record["input_roles"]

      _ ->
        false
    end
  end

  defp valid_parent?(record, _registry), do: not Map.has_key?(record, "refines")

  defp scope_checks(issues, path, %{"scope" => %{"regions" => regions}} = record, registry) do
    ids = Enum.map(regions, & &1["id"])

    if ids != [] and ids == Enum.uniq(ids) and valid_parent?(record, registry) do
      Enum.reduce(regions, issues, fn region, acc ->
        if map_size(region["parameters"]) > 0 and map_size(region["tolerances"]) > 0 and
             region["evidence"] != [] do
          tolerance_checks(acc, path <> ".scope." <> region["id"], region["tolerances"])
        else
          [error(path <> ".scope", "each region needs parameters, limits and evidence") | acc]
        end
      end)
    else
      [
        error(
          path <> ".scope",
          "requires distinct regions and, for refinements, a registered base with the same implementation and input roles"
        )
        | issues
      ]
    end
  end

  defp scope_checks(issues, path, record, _registry)
       when is_map_key(record, "scope") or is_map_key(record, "refines"),
       do: [error(path <> ".scope", "refinements require a scope with regions") | issues]

  defp scope_checks(issues, _, _, _), do: issues

  defp registry_checks(issues, path, record, registry) do
    case Map.fetch(registry, record["id"]) do
      {:ok, expected} ->
        Enum.reduce(ModelValidation.RecordConditions.fields(), issues, fn field, acc ->
          if Map.fetch(record, field) == Map.fetch(expected, field) do
            acc
          else
            [
              error(
                path <> "." <> field,
                "must match registered validation record " <> String.replace(field, "_", " ")
              )
              | acc
            ]
          end
        end)

      :error ->
        issues
    end
  end
end
