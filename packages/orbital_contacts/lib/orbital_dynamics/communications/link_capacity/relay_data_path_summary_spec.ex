defmodule OrbitalDynamics.Communications.LinkCapacity.RelayDataPathSummarySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "relay_data_path_summary.v1",
    family: "relay_data_path_summary",
    version: 1,
    nested_contracts: []

  import Orbital.Artifact.PrimitiveValidation,
    only: [expect_field_equals: 5, expect_field_equals: 6]

  alias Orbital.Artifact.CollectionAggregation
  alias OrbitalDynamics.Communications.LinkCapacity.RelayDataPath

  @model_limits {RelayDataPath, :model_limits, []}
  @custody {RelayDataPath, :statuses, [], :custody}
  @latency {RelayDataPath, :statuses, [], :latency}
  @risk {RelayDataPath, :statuses, [], :risk}

  schema_contract_field()
  schema_version_field()
  field(:model, :string, required: true, const: "artifact_only_relay_data_path_summary")
  field(:source, :string, required: true)
  field(:route_count, :integer, required: true, min: 0)
  field(:relay_route_count, :integer, required: true, min: 0)
  field(:direct_downlink_route_count, :integer, required: true, min: 0)
  field(:custody_status_counts, map_of(integer(min: 0)), required: true)
  field(:latency_status_counts, map_of(integer(min: 0)), required: true)
  field(:risk_status_counts, map_of(integer(min: 0)), required: true)
  field(:route_ids, list_of(:stable_id), required: true)
  field(:source_spacecraft_ids, list_of(:stable_id), required: true)
  field(:relay_spacecraft_ids, list_of(:stable_id), required: true)
  field(:ground_station_ids, list_of(:stable_id), required: true)
  field(:ground_downlink_contact_ids, list_of(:stable_id), required: true)
  field(:route_ids_by_custody_status, map_of(list_of(:stable_id)), required: true)
  field(:route_ids_by_latency_status, map_of(list_of(:stable_id)), required: true)
  field(:route_ids_by_risk_status, map_of(list_of(:stable_id)), required: true)
  field(:route_ids_by_ground_station_id, map_of(list_of(:stable_id)), required: true)

  field(:model_limits, list_of(enum(@model_limits)),
    required: true,
    const: {:source, @model_limits},
    const_message: "must match relay data-path capability model limits"
  )

  field :assumptions, :object, required: true do
    field(:execution_boundary, :string,
      required: true,
      const: "artifact_only_no_relay_scheduling_or_schedule_mutation"
    )

    field(:crosslink_visibility_model, :string, required: true, const: "not_evaluated")
    field(:custody_acknowledgement_delivery, :string, required: true, const: "not_performed")
    field(:provider_reservation, :string, required: true, const: "not_performed")
    field(:operator_authority, :string, required: true, const: "not_granted_by_summary")
  end

  field :rows, list_of(:object), required: true do
    field(:route_id, :stable_id, required: true)
    field(:source_spacecraft_id, :stable_id, required: true)
    field(:relay_chain_spacecraft_ids, list_of(:stable_id), required: true)
    field(:relay_hop_count, :integer, required: true, min: 0)
    field(:ground_station_id, :stable_id, required: true)
    field(:ground_downlink_contact_id, :stable_id, required: true)
    field(:custody_status, enum(@custody), required: true)
    field(:latency_status, enum(@latency), required: true)
    field(:risk_status, enum(@risk), required: true)
    field(:risk_reasons, list_of(:string), required: true)
    field(:product_ids, list_of(:stable_id), required: true)
    field(:collection_ids, list_of(:stable_id), required: true)
    field(:latency_limit_s, :number)
    field(:latency_s, :number)
  end

  field(:maximum_latency_s, :number)
  field(:maximum_latency_limit_s, :number)

  @status_counts [
    {"custody_status_counts", "custody_status"},
    {"latency_status_counts", "latency_status"},
    {"risk_status_counts", "risk_status"}
  ]

  @derived_ids [
    {"route_ids", "route_id"},
    {"source_spacecraft_ids", "source_spacecraft_id"},
    {"relay_spacecraft_ids", "relay_chain_spacecraft_ids"},
    {"ground_station_ids", "ground_station_id"},
    {"ground_downlink_contact_ids", "ground_downlink_contact_id"}
  ]

  @route_id_maps [
    {"route_ids_by_custody_status", "custody_status"},
    {"route_ids_by_latency_status", "latency_status"},
    {"route_ids_by_risk_status", "risk_status"},
    {"route_ids_by_ground_station_id", "ground_station_id"}
  ]

  # Counts, id lists and maxima must agree with the rows.
  def semantic_checks(summary, path) do
    rows = summary |> Map.get("rows", []) |> Enum.filter(&is_map/1)

    []
    |> row_hop_counts(path, rows)
    |> expect_field_equals(path, summary, "route_count", length(rows))
    |> expect_field_equals(
      path,
      summary,
      "relay_route_count",
      Enum.count(rows, &(Map.get(&1, "relay_hop_count", 0) > 0)),
      "must equal rows with relay_hop_count greater than zero"
    )
    |> expect_field_equals(
      path,
      summary,
      "direct_downlink_route_count",
      Enum.count(rows, &(Map.get(&1, "relay_hop_count", 0) == 0)),
      "must equal rows with relay_hop_count equal to zero"
    )
    |> derived(path, summary, @status_counts, &CollectionAggregation.frequency_map(rows, &1))
    |> derived(path, summary, @derived_ids, &row_stable_ids(rows, &1))
    |> derived(path, summary, @route_id_maps, &route_ids_by_field(rows, &1))
    |> expect_field_equals(
      path,
      summary,
      "maximum_latency_s",
      maximum_number(rows, "latency_s"),
      "must equal maximum row latency_s"
    )
    |> expect_field_equals(
      path,
      summary,
      "maximum_latency_limit_s",
      maximum_number(rows, "latency_limit_s"),
      "must equal maximum row latency_limit_s"
    )
    |> Enum.reverse()
  end

  defp row_hop_counts(issues, path, rows) do
    rows
    |> Enum.with_index()
    |> Enum.reduce(issues, fn {row, index}, acc ->
      expect_field_equals(
        acc,
        "#{path}.rows[#{index}]",
        row,
        "relay_hop_count",
        length(row["relay_chain_spacecraft_ids"]),
        "must equal relay_chain_spacecraft_ids count"
      )
    end)
  end

  defp derived(issues, path, summary, pairs, compute) do
    Enum.reduce(pairs, issues, fn {summary_field, row_field}, acc ->
      expect_field_equals(
        acc,
        path,
        summary,
        summary_field,
        compute.(row_field),
        "must equal row-derived #{summary_field}"
      )
    end)
  end

  defp row_stable_ids(rows, field) do
    rows
    |> Enum.flat_map(fn row -> row |> Map.get(field, []) |> List.wrap() end)
    |> sorted_unique_binary_values()
  end

  defp route_ids_by_field(rows, field) do
    rows
    |> Enum.group_by(&Map.get(&1, field), &Map.get(&1, "route_id"))
    |> Enum.reject(fn {value, route_ids} -> is_nil(value) or route_ids == [] end)
    |> Map.new(fn {value, route_ids} -> {value, sorted_unique_binary_values(route_ids)} end)
  end

  defp maximum_number(rows, field) do
    rows
    |> Enum.map(&Map.get(&1, field))
    |> Enum.filter(&is_number/1)
    |> Enum.max(fn -> nil end)
  end

  defp sorted_unique_binary_values(values) do
    values
    |> List.flatten()
    |> Enum.reject(&is_nil/1)
    |> Enum.map(&to_string/1)
    |> Enum.uniq()
    |> Enum.sort()
  end
end
