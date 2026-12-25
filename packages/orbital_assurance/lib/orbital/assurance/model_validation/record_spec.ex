defmodule Orbital.Assurance.ModelValidation.RecordSpec do
  @moduledoc """
  Contract of `validation_record.v1`: the evidence record of one validated model
  implementation (`Orbital.Assurance.ModelValidation.record/1`).

  A record whose `id` is registered must carry the registry's `model` and `known_limits`;
  the exported schema states the same through lazily built `allOf` conditions.
  """

  use Orbital.Artifact.Spec,
    contract: "validation_record.v1",
    family: "validation_record",
    version: 1,
    nested_contracts: [],
    schema_keywords: {Orbital.Assurance.ModelValidation.RecordConditions, :keywords, []}

  import Orbital.Artifact.PrimitiveValidation, only: [error: 2, expect_field_equals: 6]

  alias Orbital.Assurance.ModelValidation

  schema_contract_field()
  field :id, :stable_id, required: true
  field :model, :string, required: true
  field :implementation, :string, required: true

  field :validation_level, enum({ModelValidation, :capabilities, [], :validation_levels}),
    required: true

  field :covered_regime, :string, required: true

  field :datasets, list_of({:object, [], closed: true}), required: true do
    field :ref, :string, required: true, pattern: "^[a-z0-9][a-z0-9._-]*@sha256:[0-9a-f]{64}$"
    field :version, :string, required: true, min: 1
  end

  field :evidence, list_of(:string), required: true
  field :known_limits, list_of(:string), required: true
  field :tolerances, :map, required: true, schema: %{"additionalProperties" => true}

  def semantic_checks(record, path) do
    []
    |> tolerance_checks(path <> ".tolerances", record["tolerances"])
    |> registry_checks(path, record)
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

  defp registry_checks(issues, path, record) do
    case ModelValidation.record(record["id"]) do
      {:ok, expected} ->
        issues
        |> expect_field_equals(
          path,
          record,
          "datasets",
          expected["datasets"],
          "must match registered datasets"
        )
        |> expect_field_equals(
          path,
          record,
          "model",
          expected["model"],
          "must match registered validation record model"
        )
        |> expect_field_equals(
          path,
          record,
          "known_limits",
          expected["known_limits"],
          "must match registered validation record known limits"
        )

      :error ->
        issues
    end
  end
end
