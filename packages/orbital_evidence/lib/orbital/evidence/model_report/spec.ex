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
      field(:fixture_checks, :integer, min: 0)
    end

    field(:evidence_status, enum(~w(pass fail no_evidence)), required: true)
    field(:external_comparisons, :integer, min: 0, required: true)
    field(:isolated_external, :integer, min: 0, required: true)
    field(:composite_external, :integer, min: 0, required: true)
    field(:curated_checks, :integer, min: 0, required: true)
  end

  field :sources, map_of(:object), required: true do
    field(:kind, enum(~w(trajectory external_fixture curated)), required: true)
    field(:scope, :string, required: true, min: 1)

    field :dataset, :object do
      field(:ref, :string,
        required: true,
        pattern: "^standard_suite[.][a-z0-9_]+@sha256:[0-9a-f]{64}$"
      )

      field(:version, :string, required: true, min: 1)
    end

    field(:artifact, :map, required: true)
    field(:artifact_sha256, :string, required: true, pattern: "^[0-9a-f]{64}$")
    field(:case_models, map_of(list_of(:string)), required: true)
  end

  def semantic_checks(report, path) do
    r = Orbital.Artifact.Encoding.stringify_keys(report)
    records = Map.new(r["models"], fn {id, row} -> {id, row["claim"]} end)

    sources =
      Map.new(r["sources"], fn {id, s} -> {id, Map.drop(s, ~w(case_models artifact_sha256))} end)

    links = Map.new(r["sources"], fn {id, s} -> {id, s["case_models"]} end)

    valid =
      Enum.all?(records, fn {id, claim} ->
        claim["id"] == id and
          match?(
            {:ok, _},
            Orbital.Artifact.Catalog.validate(claim, contract: "validation_record.v1")
          )
      end)

    if valid and ModelReport.build(records, sources, links) == {:ok, r},
      do: [],
      else: [
        PrimitiveValidation.error(path, "inconsistent model claims, evidence bindings or results")
      ]
  end
end
