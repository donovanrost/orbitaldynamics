defmodule Orbital.Evidence.ModelReport.Spec do
  @moduledoc "Declared model regimes and attributable, content-bound comparison evidence."
  use Orbital.Artifact.Spec,
    contract: "model_validation_report.v1",
    family: "model_validation_report",
    version: 1,
    nested_contracts: []

  alias Orbital.Evidence.ModelReport
  alias Orbital.Artifact.PrimitiveValidation
  schema_version_field()
  schema_contract_field(required: true)
  field(:status, enum(~w(pass fail)), required: true)
  field(:known_limits, list_of(:string), required: true)

  field :models, map_of(:object), required: true do
    field(:claim, :map, required: true)

    field :evidence, list_of(:object), required: true do
      field(:source, :string, required: true)
      field(:case, :string, required: true)
      field(:kind, enum(~w(trajectory external_fixture curated)), required: true)
      field(:status, enum(~w(pass fail)), required: true)
      field(:with, list_of(:string), required: true)
      field(:inputs, list_of(:map))
      field(:findings, list_of(:map))
      field(:fixture_checks, :integer, min: 0)
    end

    field(:evidence_status, enum(~w(pass fail no_evidence)), required: true)
    field(:external_comparisons, :integer, min: 0, required: true)
    field(:isolated_external, :integer, min: 0, required: true)
    field(:composite_external, :integer, min: 0, required: true)
    field(:input_failures, :integer, min: 0, required: true)
    field(:input_warnings, :integer, min: 0, required: true)
    field(:curated_checks, :integer, min: 0, required: true)
  end

  field :sources, map_of(:object), required: true do
    field(:kind, enum(~w(trajectory external_fixture curated)), required: true)
    field(:scope, :string, required: true, min: 1)

    field :dataset, :object, closed: true do
      field(:ref, :string,
        required: true,
        pattern: Orbital.Artifact.Patterns.dataset_ref()
      )

      field(:version, :string, required: true, min: 1)
    end

    field(:parameters, :map)
    field(:artifact, :map, required: true)
    field(:artifact_sha256, :string, required: true, pattern: Orbital.Artifact.Patterns.sha256())
    field(:case_inputs, map_of(list_of(:map)))
    field(:reference_data_checks, :map)
    field(:input_binding_sha256, :string, pattern: Orbital.Artifact.Patterns.sha256())
    field(:case_models, map_of(list_of(:string)), required: true)
  end

  def semantic_checks(report, path) do
    r = Orbital.Artifact.Encoding.stringify_keys(report)
    records = Map.new(r["models"], fn {id, row} -> {id, row["claim"]} end)

    sources =
      Map.new(r["sources"], fn {id, s} ->
        {id, Map.drop(s, ~w(case_models artifact_sha256 input_binding_sha256))}
      end)

    links = Map.new(r["sources"], fn {id, s} -> {id, s["case_models"]} end)

    valid =
      Enum.all?(records, fn {id, claim} ->
        claim["id"] == id and
          match?(
            {:ok, _},
            Orbital.Artifact.Catalog.validate(claim, contract: "validation_record.v1")
          )
      end)

    with :ok <- verify_records(records),
         true <- valid and ModelReport.build(records, sources, links) == {:ok, r} do
      []
    else
      {:error, reason} ->
        [PrimitiveValidation.error(path, "invalid truth dataset #{inspect(reason)}")]

      _ ->
        [
          PrimitiveValidation.error(
            path,
            "inconsistent model claims, evidence bindings or results"
          )
        ]
    end
  end

  defp verify_records(records) do
    Orbital.Evidence.Truth.verify(
      Enum.flat_map(records, fn {_, record} -> List.wrap(record["datasets"]) end)
    )
  end
end
