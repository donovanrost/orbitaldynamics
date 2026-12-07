defmodule Orbital.ReplanningEvidence.ConstraintDownlinkShortfallPressureEvents do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias Orbital.ReplanningEvidence.ConstraintPressureContext
  alias Orbital.CampaignEvidence.ScalarValues
  alias Orbital.CampaignEvidence.ObjectivePressure.ScoreTermIdentifiers

  @contexts [
    [],
    ["throughput_model"],
    ["activity_context"],
    ["source_contact"],
    ["source_contact", "throughput_model"],
    ["source_contact", "activity_context"]
  ]

  @shortfall_fields ~w(selected_downlink_shortfall_mb downlink_shortfall_mb
                       actual_downlink_shortfall_mb selected_data_volume_shortfall_mb
                       data_volume_shortfall_mb actual_data_volume_shortfall_mb
                       missing_data_volume_mb required_data_volume_gap_mb)

  def events(row, source_path) do
    if shortfall_metric?(row["metric"]) do
      shortfall = shortfall(row)
      station_id = ground_station_id(row)

      if is_number(shortfall) and shortfall > 0.0 and ScalarValues.stable_id_string?(station_id) do
        planned_downlink_mb = planned_downlink_mb(row)
        downlink_sources = downlink_sources(row)

        [
          %{
            "type" => "downlink_completion_gap",
            "required_downlink_mb" => required_downlink_mb(row, shortfall),
            "planned_downlink_mb" => planned_downlink_mb,
            "scenario_id" => ConstraintPressureContext.scenario_id(row),
            "ground_station_id" => station_id,
            "starts_at_s" => window_start_s(row),
            "ends_at_s" => window_end_s(row),
            "required_contacts" => required_contacts(row),
            "planned_contacts" => planned_contacts(row),
            "source_activity_ids" => ConstraintPressureContext.source_activity_ids(row),
            "downlink_demand_sources" => downlink_sources,
            "downlink_completion_sources" => downlink_sources,
            "constraint_id" => row["constraint_id"],
            "constraint_metric" => row["metric"],
            "constraint_status" => row["status"],
            "violation_severity" => row["violation_severity"],
            "derivation_reasons" => [
              "constraint_report_#{row["status"]}",
              "constraint_downlink_shortfall"
            ],
            "feedback_source" => source_path,
            "feedback_scope" => "constraint_report",
            "trust_boundary" => ConstraintPressureContext.trust_boundary(row)
          }
          |> Encoding.compact_map()
        ]
      else
        []
      end
    else
      []
    end
  end

  defp shortfall_metric?(metric)
       when metric in [
              "selected_downlink_shortfall_mb",
              "max_selected_downlink_shortfall_mb",
              "downlink_shortfall_mb",
              "actual_downlink_shortfall_mb",
              "selected_data_volume_shortfall_mb",
              "max_selected_data_volume_shortfall_mb",
              "data_volume_shortfall_mb",
              "actual_data_volume_shortfall_mb",
              "missing_data_volume_mb",
              "required_data_volume_gap_mb"
            ],
       do: true

  defp shortfall_metric?(_metric), do: false

  defp shortfall(row) do
    ([row["value"]] ++
       scoped_values(row, @contexts, @shortfall_fields, :context_major) ++
       ConstraintPressureContext.contact_downlink_field_values(row, @shortfall_fields))
    |> first_numeric()
  end

  defp planned_downlink_mb(row) do
    downlink_number(
      row,
      [
        "planned_downlink_mb",
        "selected_downlink_mb",
        "actual_downlink_mb",
        "planned_data_volume_mb",
        "selected_data_volume_mb",
        "actual_data_volume_mb",
        "delivered_data_volume_mb",
        "received_data_volume_mb",
        "planned_volume_mb",
        "selected_volume_mb",
        "actual_volume_mb"
      ]
    )
    |> case do
      value when is_number(value) -> max(value, 0.0)
      _value -> 0.0
    end
  end

  defp required_downlink_mb(row, shortfall) do
    downlink_number(
      row,
      [
        "required_downlink_mb",
        "target_downlink_mb",
        "downlink_requirement_mb",
        "required_volume_mb",
        "required_data_volume_mb",
        "target_volume_mb",
        "target_data_volume_mb",
        "min_downlink_mb"
      ]
    )
    |> case do
      value when is_number(value) -> max(value, 0.0)
      _value -> max(planned_downlink_mb(row) + shortfall, shortfall)
    end
  end

  defp downlink_number(row, fields) do
    (scoped_values(row, @contexts, fields, :field_major) ++
       ConstraintPressureContext.contact_downlink_field_values(row, fields))
    |> first_numeric()
  end

  defp downlink_sources(row) do
    fields = [
      "downlink_demand_source",
      "downlink_demand_sources",
      "downlink_completion_source",
      "downlink_completion_sources"
    ]

    row
    |> scoped_values(Enum.take(@contexts, 3), fields, :field_major)
    |> Kernel.++(ConstraintPressureContext.contact_downlink_field_values(row, fields))
    |> List.flatten()
    |> Enum.map(&Encoding.encode_value(&1))
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp ground_station_id(row) do
    (Enum.map(
       ~w(ground_station_id station_id source_ground_station_id selected_ground_station_id),
       &row[&1]
     ) ++
       Enum.map(
         ~w(ground_station station source_ground_station selected_ground_station),
         &ScoreTermIdentifiers.entity_id(row[&1], ["ground_station_id", "station_id", "id"])
       ) ++
       [
         ConstraintPressureContext.contact_downlink_field_values(row, [
           "ground_station_id",
           "station_id"
         ]),
         ConstraintPressureContext.contact_entity_ids(row, ["ground_station", "station"], [
           "ground_station_id",
           "station_id",
           "id"
         ])
       ])
    |> List.flatten()
    |> Enum.find(&ScalarValues.stable_id_string?(&1))
  end

  defp window_start_s(row),
    do: first_number(row, ["starts_at_s", "start_s", "window_starts_at_s"])

  defp window_end_s(row),
    do: first_number(row, ["ends_at_s", "end_s", "window_ends_at_s"])

  defp required_contacts(row) do
    first_number(
      row,
      ["required_contacts", "required_contact_count", "expected_contact_count"]
    )
  end

  defp planned_contacts(row) do
    first_number(
      row,
      ["planned_contacts", "selected_contact_count", "planned_contact_count"]
    )
  end

  defp first_number(row, fields) do
    (Enum.map(fields, &row[&1]) ++
       ConstraintPressureContext.contact_downlink_field_values(row, fields))
    |> List.flatten()
    |> first_numeric()
  end

  defp first_numeric(values) do
    values
    |> Enum.map(&ScalarValues.numeric_or_nil(&1))
    |> Enum.find(&is_number/1)
  end

  # The nested maps a row's downlink fields may sit in, in precedence order.
  defp scoped_values(row, contexts, fields, :context_major) do
    for context <- contexts, field <- fields, do: get_in(row, context ++ [field])
  end

  defp scoped_values(row, contexts, fields, :field_major) do
    for field <- fields, context <- contexts, do: get_in(row, context ++ [field])
  end
end
