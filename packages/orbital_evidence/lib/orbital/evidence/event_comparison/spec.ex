defmodule Orbital.Evidence.EventComparison.Spec do
  @moduledoc "Replayable comparisons of independently timed events."
  use Orbital.Artifact.Spec,
    contract: "event_comparison.v1",
    family: "event_comparison",
    version: 1,
    nested_contracts: []

  alias Orbital.Evidence.EventComparison
  alias EventComparison.Event
  schema_version_field()
  schema_contract_field(required: true)
  field(:start_s, :number, required: true)
  field(:end_s, :number, required: true)
  field(:time_scale, :string, required: true)
  field(:status, enum(~w(pass fail)), required: true)

  field :rules, map_of(:object), required: true do
    field(:status, enum(~w(pass fail)), required: true)
    field(:reason, :string)

    field :policy, :object, required: true do
      field(:pairing_bound_s, :number, required: true)
      field(:rationale, :string, required: true)
      field(:absolute_s, :number)

      field :geometric, :object do
        field(:value, :number, required: true)
        field(:unit, :string, required: true)
      end

      field(:max_bracket_s, :number)
      field(:edge_guard_s, :number)
      field(:grazing_margin, :number)
      field(:direction_source, :string)
      field(:expect_empty, :boolean)
    end

    field :pairs, list_of(:object), required: true do
      field(:reference, :map, required: true)
      field(:observed, :map, required: true)
      field(:signed_error_s, :number, required: true)
      field(:absolute_error_s, :number, required: true)
      field(:root_bracket_passed, :boolean, required: true)
      field(:tolerance_s, :number)
      field(:ratio, :number)
      field(:reason, :string)
      field(:status, enum(~w(pass fail)), required: true)
    end

    field(:missing, list_of(:map), required: true)
    field(:extra, list_of(:map), required: true)
    field(:truncated_reference, list_of(:map), required: true)
    field(:truncated_observed, list_of(:map), required: true)
    field(:missing_counts, :map, required: true)
    field(:extra_counts, :map, required: true)
    field(:reference_count, :integer, required: true)
    field(:observed_count, :integer, required: true)
    field(:paired_count, :integer, required: true)
    field(:truncated_count, :integer, required: true)
    field(:worst_error_index, :integer)
    field(:worst_ratio_index, :integer)
    field(:max_absolute_error_s, :number)
  end

  def semantic_checks(report, path) do
    if replay?(report),
      do: [],
      else: [
        Orbital.Artifact.PrimitiveValidation.error(path, "event comparison does not match replay")
      ]
  end

  defp replay?(report) do
    rules = report["rules"]
    policies = Map.new(rules, fn {k, r} -> {k, r["policy"]} end)
    reference = events(rules, "reference", "missing")
    observed = events(rules, "observed", "extra")

    EventComparison.compare(
      reference,
      observed,
      policies,
      {report["start_s"], report["end_s"]},
      report["time_scale"]
    ) == {:ok, report}
  rescue
    _ -> false
  end

  defp events(rules, side, unpaired) do
    rules
    |> Enum.flat_map(fn {kind, r} ->
      rows =
        Enum.map(r["pairs"], & &1[side]) ++
          Enum.map(r[unpaired] ++ r["truncated_" <> side], & &1["event"])

      Enum.map(rows, fn e ->
        %Event{
          kind: kind,
          source_index: e["source_index"],
          epoch_s: e["epoch_s"],
          direction: String.to_existing_atom(e["direction"]),
          truncated: e["truncated"] && String.to_existing_atom(e["truncated"]),
          rate: e["rate"],
          margin: e["margin"],
          peak: e["peak"],
          duration_s: e["duration_s"],
          bracket_s: e["bracket_s"] && List.to_tuple(e["bracket_s"])
        }
      end)
    end)
    |> Enum.sort_by(& &1.source_index)
  end
end
