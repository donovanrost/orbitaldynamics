defmodule Orbital.Studies.CheckpointSpec do
  @moduledoc """
  Contract of `study_checkpoint.v2`, the local-study checkpoint file written by
  `Orbital.Studies.Checkpoint`.

  Describes the JSON document: the study identity, the completed scenario payloads with their
  hashes, and the content hash that seals the file. The semantic checks cover the invariants
  that do not need the original study: the declared count, the scenario ordering, and unique
  scenario indexes. Identity, payload decoding and hash verification against the study stay
  with `Orbital.Studies.Checkpoint`, which holds the data they need.
  """

  use Orbital.Artifact.Spec,
    contract: "study_checkpoint.v2",
    family: "study_checkpoint",
    version: 2,
    nested_contracts: []

  import Orbital.Artifact.PrimitiveValidation, only: [error: 2, expect_field_equals: 6]

  @sha256 Orbital.Artifact.Patterns.sha256()

  schema_contract_field()
  schema_version_field()

  field :identity, :object, required: true do
    field :manifest, :object, required: true do
      field :sha256, :string, required: true, pattern: @sha256
    end

    field :study, :object, required: true do
      field :id, :string, required: true
      field :scenario_count, :integer, required: true, min: 0
      field :sha256, :string, required: true, pattern: @sha256
    end

    field :model, :object, required: true do
      field :propagator, :string, required: true
      field :sha256, :string, required: true, pattern: @sha256
    end

    field :datasets, :object, required: true do
      field :sha256, :string, required: true, pattern: @sha256
    end

    field :implementation, :object, required: true do
      field :sha256, :string, required: true, pattern: @sha256
      field :code, map_of(:string), required: true
      field :native, map_of(:string), required: true

      field :runtime, :object, required: true do
        field :applications, map_of(:string), required: true
        field :elixir_version, :string, required: true
        field :otp_release, :string, required: true
        field :erts_version, :string, required: true
        field :nif_version, :string, required: true
        field :system_architecture, :string, required: true
      end
    end

    field :run_options, :object, required: true do
      field :sha256, :string, required: true, pattern: @sha256
    end

    field :scenario_manifest, list_of(:object), required: true do
      field :scenario_index, :integer, required: true, min: 0
      field :scenario_id, :string, required: true
      field :scenario_sha256, :string, required: true, pattern: @sha256
    end
  end

  field :completed_scenario_count, :integer, required: true, min: 0

  field :completed_scenarios, list_of(:object), required: true do
    field :scenario_index, :integer, required: true, min: 0
    field :scenario_id, :string, required: true
    field :payload_encoding, :string, required: true, const: "erlang_term_v1"
    field :payload_sha256, :string, required: true, pattern: @sha256
    field :payload, :string, required: true
  end

  field :write_sequence, :integer, required: true, min: 0
  field :content_sha256, :string, required: true, pattern: @sha256

  def semantic_checks(checkpoint, path) do
    entries = checkpoint["completed_scenarios"]
    indexes = Enum.map(entries, & &1["scenario_index"])

    []
    |> expect_field_equals(
      path,
      checkpoint,
      "completed_scenario_count",
      length(entries),
      "must equal completed_scenarios count"
    )
    |> unique_indexes(path <> ".completed_scenarios", indexes)
    |> known_indexes(path, checkpoint["identity"]["scenario_manifest"], entries)
  end

  defp unique_indexes(issues, path, indexes) do
    if length(Enum.uniq(indexes)) == length(indexes),
      do: issues,
      else: [error(path, "must not repeat a scenario_index") | issues]
  end

  # Every completed scenario must be one the identity's scenario manifest declares, with the same id.
  defp known_indexes(issues, path, manifest_rows, entries) do
    ids = Map.new(manifest_rows, &{&1["scenario_index"], &1["scenario_id"]})

    entries
    |> Enum.with_index()
    |> Enum.reduce(issues, fn {entry, position}, acc ->
      entry_path = "#{path}.completed_scenarios[#{position}]"

      scenario_id = entry["scenario_id"]

      case Map.fetch(ids, entry["scenario_index"]) do
        {:ok, ^scenario_id} ->
          acc

        {:ok, _other_id} ->
          [error(entry_path <> ".scenario_id", "must match the identity scenario manifest") | acc]

        :error ->
          [
            error(
              entry_path <> ".scenario_index",
              "must be declared by the identity scenario manifest"
            )
            | acc
          ]
      end
    end)
  end
end
