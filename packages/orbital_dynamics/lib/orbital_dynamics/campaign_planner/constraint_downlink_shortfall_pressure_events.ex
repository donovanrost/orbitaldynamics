defmodule OrbitalDynamics.CampaignPlanner.ConstraintDownlinkShortfallPressureEvents do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.ConstraintPressureContext
  alias OrbitalDynamics.CampaignPlanner.ScalarValues
  alias OrbitalDynamics.CampaignPlanner.ScoreTermIdentifiers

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
    [
      row["value"],
      row["selected_downlink_shortfall_mb"],
      row["downlink_shortfall_mb"],
      row["actual_downlink_shortfall_mb"],
      row["selected_data_volume_shortfall_mb"],
      row["data_volume_shortfall_mb"],
      row["actual_data_volume_shortfall_mb"],
      row["missing_data_volume_mb"],
      row["required_data_volume_gap_mb"],
      get_in(row, ["throughput_model", "selected_downlink_shortfall_mb"]),
      get_in(row, ["throughput_model", "downlink_shortfall_mb"]),
      get_in(row, ["throughput_model", "actual_downlink_shortfall_mb"]),
      get_in(row, ["throughput_model", "selected_data_volume_shortfall_mb"]),
      get_in(row, ["throughput_model", "data_volume_shortfall_mb"]),
      get_in(row, ["throughput_model", "actual_data_volume_shortfall_mb"]),
      get_in(row, ["throughput_model", "missing_data_volume_mb"]),
      get_in(row, ["throughput_model", "required_data_volume_gap_mb"]),
      get_in(row, ["activity_context", "selected_downlink_shortfall_mb"]),
      get_in(row, ["activity_context", "downlink_shortfall_mb"]),
      get_in(row, ["activity_context", "actual_downlink_shortfall_mb"]),
      get_in(row, ["activity_context", "selected_data_volume_shortfall_mb"]),
      get_in(row, ["activity_context", "data_volume_shortfall_mb"]),
      get_in(row, ["activity_context", "actual_data_volume_shortfall_mb"]),
      get_in(row, ["activity_context", "missing_data_volume_mb"]),
      get_in(row, ["activity_context", "required_data_volume_gap_mb"]),
      get_in(row, ["source_contact", "selected_downlink_shortfall_mb"]),
      get_in(row, ["source_contact", "downlink_shortfall_mb"]),
      get_in(row, ["source_contact", "actual_downlink_shortfall_mb"]),
      get_in(row, ["source_contact", "selected_data_volume_shortfall_mb"]),
      get_in(row, ["source_contact", "data_volume_shortfall_mb"]),
      get_in(row, ["source_contact", "actual_data_volume_shortfall_mb"]),
      get_in(row, ["source_contact", "missing_data_volume_mb"]),
      get_in(row, ["source_contact", "required_data_volume_gap_mb"]),
      get_in(row, ["source_contact", "throughput_model", "selected_downlink_shortfall_mb"]),
      get_in(row, ["source_contact", "throughput_model", "downlink_shortfall_mb"]),
      get_in(row, ["source_contact", "throughput_model", "actual_downlink_shortfall_mb"]),
      get_in(row, ["source_contact", "throughput_model", "selected_data_volume_shortfall_mb"]),
      get_in(row, ["source_contact", "throughput_model", "data_volume_shortfall_mb"]),
      get_in(row, ["source_contact", "throughput_model", "actual_data_volume_shortfall_mb"]),
      get_in(row, ["source_contact", "throughput_model", "missing_data_volume_mb"]),
      get_in(row, ["source_contact", "throughput_model", "required_data_volume_gap_mb"]),
      get_in(row, ["source_contact", "activity_context", "selected_downlink_shortfall_mb"]),
      get_in(row, ["source_contact", "activity_context", "downlink_shortfall_mb"]),
      get_in(row, ["source_contact", "activity_context", "actual_downlink_shortfall_mb"]),
      get_in(row, ["source_contact", "activity_context", "selected_data_volume_shortfall_mb"]),
      get_in(row, ["source_contact", "activity_context", "data_volume_shortfall_mb"]),
      get_in(row, ["source_contact", "activity_context", "actual_data_volume_shortfall_mb"]),
      get_in(row, ["source_contact", "activity_context", "missing_data_volume_mb"]),
      get_in(row, ["source_contact", "activity_context", "required_data_volume_gap_mb"])
    ]
    |> Kernel.++(
      ConstraintPressureContext.contact_downlink_field_values(row, [
        "selected_downlink_shortfall_mb",
        "downlink_shortfall_mb",
        "actual_downlink_shortfall_mb",
        "selected_data_volume_shortfall_mb",
        "data_volume_shortfall_mb",
        "actual_data_volume_shortfall_mb",
        "missing_data_volume_mb",
        "required_data_volume_gap_mb"
      ])
    )
    |> Enum.map(&ScalarValues.numeric_or_nil(&1))
    |> Enum.find(&is_number/1)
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
    fields
    |> Enum.flat_map(fn field ->
      [
        row[field],
        get_in(row, ["throughput_model", field]),
        get_in(row, ["activity_context", field]),
        get_in(row, ["source_contact", field]),
        get_in(row, ["source_contact", "throughput_model", field]),
        get_in(row, ["source_contact", "activity_context", field])
      ]
    end)
    |> Kernel.++(ConstraintPressureContext.contact_downlink_field_values(row, fields))
    |> Enum.map(&ScalarValues.numeric_or_nil(&1))
    |> Enum.find(&is_number/1)
  end

  defp downlink_sources(row) do
    fields = [
      "downlink_demand_source",
      "downlink_demand_sources",
      "downlink_completion_source",
      "downlink_completion_sources"
    ]

    fields
    |> Enum.flat_map(fn field ->
      [
        row[field],
        get_in(row, ["throughput_model", field]),
        get_in(row, ["activity_context", field])
      ]
    end)
    |> Kernel.++(ConstraintPressureContext.contact_downlink_field_values(row, fields))
    |> List.flatten()
    |> Enum.map(&Encoding.encode_value(&1))
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp ground_station_id(row) do
    [
      row["ground_station_id"],
      row["station_id"],
      row["source_ground_station_id"],
      row["selected_ground_station_id"],
      ScoreTermIdentifiers.entity_id(row["ground_station"], [
        "ground_station_id",
        "station_id",
        "id"
      ]),
      ScoreTermIdentifiers.entity_id(row["station"], ["ground_station_id", "station_id", "id"]),
      ScoreTermIdentifiers.entity_id(row["source_ground_station"], [
        "ground_station_id",
        "station_id",
        "id"
      ]),
      ScoreTermIdentifiers.entity_id(row["selected_ground_station"], [
        "ground_station_id",
        "station_id",
        "id"
      ]),
      ConstraintPressureContext.contact_downlink_field_values(row, [
        "ground_station_id",
        "station_id"
      ]),
      ConstraintPressureContext.contact_entity_ids(row, ["ground_station", "station"], [
        "ground_station_id",
        "station_id",
        "id"
      ])
    ]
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
    fields
    |> Enum.map(&row[&1])
    |> Kernel.++(ConstraintPressureContext.contact_downlink_field_values(row, fields))
    |> List.flatten()
    |> Enum.map(&ScalarValues.numeric_or_nil(&1))
    |> Enum.find(&is_number/1)
  end
end
