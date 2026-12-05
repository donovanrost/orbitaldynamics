defmodule OrbitalDynamics.CampaignPlanner.ConstraintPressureContext do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.ScalarValues
  alias OrbitalDynamics.CampaignPlanner.ScoreTermIdentifiers

  def contact_downlink_field_values(row, fields) do
    [
      row["selected_contact"],
      row["selected_contacts"],
      row["source_contact"],
      row["source_contacts"],
      row["contact"],
      row["contacts"]
    ]
    |> Enum.flat_map(&contact_downlink_values(&1, fields))
  end

  def source_activity_ids(row) do
    [
      row["activity_id"],
      row["activity_ids"],
      row["source_activity_id"],
      row["source_activity_ids"],
      row["selected_contact_id"],
      row["selected_contact_ids"],
      row["selected_contact"],
      row["selected_contacts"],
      row["source_contact_id"],
      row["source_contact_ids"],
      row["source_contact"],
      row["source_contacts"],
      row["contact_id"],
      row["contact_ids"],
      row["contact"],
      row["contacts"]
    ]
    |> Enum.flat_map(&source_activity_id_values(&1))
    |> Enum.filter(&ScalarValues.stable_id_string?(&1))
    |> Enum.uniq()
    |> Enum.sort()
    |> case do
      [] -> nil
      ids -> ids
    end
  end

  def scenario_id(row) do
    [
      row["scenario_id"],
      row["spacecraft_id"],
      contact_downlink_field_values(
        row,
        [
          "scenario_id",
          "spacecraft_id",
          "satellite_id"
        ]
      )
    ]
    |> List.flatten()
    |> Enum.find(&ScalarValues.stable_id_string?(&1))
  end

  def contact_entity_ids(row, fields, entity_keys) do
    [
      row["selected_contact"],
      row["selected_contacts"],
      row["source_contact"],
      row["source_contacts"],
      row["contact"],
      row["contacts"]
    ]
    |> Enum.flat_map(&contact_entity_id_values(&1, fields, entity_keys))
  end

  def trust_boundary(row) do
    Map.get(row, "trust_boundary") ||
      get_in(row, ["provenance", "trust_boundary"]) ||
      row["_source_report_trust_boundary"]
  end

  defp contact_downlink_values(values, fields) when is_list(values) do
    Enum.flat_map(values, &contact_downlink_values(&1, fields))
  end

  defp contact_downlink_values(%{} = contact, fields) do
    contact = Encoding.stringify_keys(contact)

    fields
    |> Enum.flat_map(fn field ->
      [
        contact[field],
        get_in(contact, ["throughput_model", field]),
        get_in(contact, ["activity_context", field])
      ]
    end)
  end

  defp contact_downlink_values(_contact, _fields), do: []

  defp source_activity_id_values(values) when is_list(values) do
    Enum.flat_map(values, &source_activity_id_values(&1))
  end

  defp source_activity_id_values(%{} = entity) do
    entity = Encoding.stringify_keys(entity)

    [
      entity["activity_id"],
      entity["source_activity_id"],
      entity["contact_id"],
      entity["id"]
    ]
  end

  defp source_activity_id_values(value), do: [value]

  defp contact_entity_id_values(values, fields, entity_keys) when is_list(values) do
    Enum.flat_map(values, &contact_entity_id_values(&1, fields, entity_keys))
  end

  defp contact_entity_id_values(%{} = contact, fields, entity_keys) do
    contact = Encoding.stringify_keys(contact)

    fields
    |> Enum.flat_map(fn field ->
      [
        contact[field],
        get_in(contact, ["activity_context", field])
      ]
    end)
    |> Enum.map(&ScoreTermIdentifiers.entity_id(&1, entity_keys))
  end

  defp contact_entity_id_values(_contact, _fields, _entity_keys), do: []
end
