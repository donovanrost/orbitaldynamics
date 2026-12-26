defmodule Orbital.Activity.RealizedActivitySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "realized_activity.v2",
    family: "realized_activity",
    version: 2,
    closed: true,
    semantic_checks: :after_primitives,
    nested_contracts: [],
    schema_keywords: [
      {"allOf",
       [
         %{
           "if" => %{
             "anyOf" => [
               %{"required" => ["manifest_id"]},
               %{"required" => ["handoff_row_id"]},
               %{"required" => ["plan_revision"]}
             ]
           },
           "then" => %{
             "required" => ~w(manifest_id handoff_row_id plan_revision planned_activity_id),
             "properties" => %{
               "status" => %{"enum" => ~w(completed partial failed missed canceled rejected)}
             },
             "if" => %{"properties" => %{"status" => %{"enum" => ~w(completed partial failed)}}},
             "then" => %{"required" => ~w(actual_starts_at_s actual_ends_at_s)},
             "else" => %{
               "not" => %{
                 "anyOf" => [
                   %{"required" => ["actual_starts_at_s"]},
                   %{"required" => ["actual_ends_at_s"]}
                 ]
               }
             }
           }
         },
         %{
           "if" => %{"properties" => %{"status" => %{"const" => "partial"}}},
           "then" => %{"required" => ["completed_fraction"]}
         },
         %{
           "if" => %{
             "anyOf" => [
               %{"required" => ["provider"]},
               %{"required" => ["adapter"]},
               %{"required" => ["adapter_version"]},
               %{"required" => ["external_id"]}
             ]
           },
           "then" => %{
             "anyOf" => [
               %{"required" => ["trust_boundary"]},
               %{
                 "properties" => %{
                   "provenance" => %{
                     "additionalProperties" => true,
                     "properties" => %{"trust_boundary" => %{"type" => "string"}},
                     "required" => ["trust_boundary"],
                     "type" => "object"
                   }
                 },
                 "required" => ["provenance"]
               }
             ],
             "required" => ["external_id"]
           }
         }
       ]}
    ]

  schema_contract_field()
  field :id, :stable_id, required: true

  field :status,
        enum([
          "completed",
          "executed",
          "partial",
          "missed",
          "failed",
          "delayed",
          "canceled",
          "rejected"
        ]),
        required: true

  field :manifest_id, :stable_id
  field :handoff_row_id, :stable_id

  field :plan_revision, :string,
    pattern: Orbital.Artifact.Patterns.sha256("timeline_revision.sha256:")

  field :deviations, list_of({:object, [], closed: true}) do
    field :kind, :stable_id, required: true
    field :detail, :string
  end

  field :scenario_id, :stable_id
  field :feedback_status, :string
  field :source_quality, :string
  field :planned_activity_id, :stable_id
  field :timeline_id, :stable_id

  field :actual_starts_at_s, :number,
    schema: %{
      "description" => "SI seconds in the time basis of the plan identified by the binding."
    }

  field :actual_ends_at_s, :number,
    schema: %{
      "description" => "SI seconds in the time basis of the plan identified by the binding."
    }

  field :completed_fraction, :number, min: 0.0, max: 1.0
  field :reason, :string
  field :received_at, :string
  field :ingested_at, :string
  field :type, :string
  field :direction, :string
  field :ground_station_id, :stable_id

  field :target_id, :stable_id

  field :spacecraft_id, :stable_id

  field :source_window_id, :stable_id
  field :resource_id, :stable_id
  field :resource_source_quality, :string
  field :resource_trust_boundary, :string
  field :resource_trust_boundary_status, :string
  field :resource_provenance, :map
  field :resource_blocking_dimension, :string
  field :fuel_margin, :number, min: 0.0, max: 1.0
  field :power_margin, :number, min: 0.0, max: 1.0
  field :storage_margin, :number, min: 0.0, max: 1.0
  field :downlink_margin, :number, min: 0.0, max: 1.0
  field :battery_capacity_wh, :number, min: 0.0
  field :battery_energy_used_wh, :number, min: 0.0
  field :battery_energy_generated_wh, :number, min: 0.0
  field :battery_state_of_charge, :number, min: 0.0, max: 1.0
  field :spacecraft_available, :boolean
  field :payload_available, :boolean
  field :antenna_available, :boolean
  field :degraded, :boolean
  field :mode, :string
  field :incompatible_activity_types, list_of(:string)
  field :suppressed_activity_types, list_of(:string)
  field :collection_id, :stable_id
  field :product_id, :stable_id
  field :product_ids, list_of(:stable_id)
  field :payload_id, :stable_id
  field :instrument_id, :stable_id
  field :data_volume_mb, :number
  field :planned_data_volume_mb, :number
  field :actual_data_volume_mb, :number
  field :estimated_data_volume_mb, :number
  field :estimated_storage_mb, :number
  field :estimated_downlink_mb, :number
  field :required_downlink_mb, :number
  field :collection_ends_at_s, :number
  field :planned_delivery_at_s, :number
  field :actual_delivery_at_s, :number
  field :max_latency_s, :number
  field :planned_latency_s, :number
  field :actual_latency_s, :number
  field :planned_estimated_throughput_mb, :number
  field :actual_throughput_mb, :number
  field :target_priority, :number
  field :contact_success, :boolean
  field :contact_result, :string
  field :contact_success_factor, :number, min: 0.0, max: 1.0
  field :contact_success_factor_source, :string
  field :command_success, :boolean
  field :command_result, :string
  field :command_success_factor, :number, min: 0.0, max: 1.0
  field :command_success_factor_source, :string
  field :observation_success, :boolean
  field :observation_result, :string
  field :observation_success_factor, :number, min: 0.0, max: 1.0
  field :observation_success_factor_source, :string
  field :image_quality_score, :number, min: 0.0, max: 1.0
  field :image_quality_status, :string
  field :image_quality_source, :string
  field :cloud_cover_fraction, :number, min: 0.0, max: 1.0
  field :blur_score, :number, min: 0.0, max: 1.0
  field :maneuver_success, :boolean
  field :maneuver_result, :string
  field :maneuver_success_factor, :number, min: 0.0, max: 1.0
  field :maneuver_success_factor_source, :string
  field :feedback_weight, :number, min: 0
  field :feedback_weight_source, :string
  field :delta_v_km_s, vector(3)
  field :delta_v_magnitude_km_s, :number

  field :execution_uncertainty, :object do
    field :delta_v_3sigma_km_s, vector(3)
    field :delta_v_3sigma_magnitude_km_s, :number
    field :model, :string
    field :source, :string
    field :timing_3sigma_s, :number
  end

  field :execution_uncertainty_status, :string
  field :timing_3sigma_s, :number
  field :delta_v_3sigma_km_s, vector(3)
  field :delta_v_3sigma_magnitude_km_s, :number
  field :execution_uncertainty_source, :string
  field :pointing_mode, :string
  field :pointing_target_id, :stable_id
  field :boresight_axis, :string
  field :off_nadir_angle_deg, :number
  field :slew_angle_deg, :number
  field :slew_rate_deg_s, :number
  field :pointing_error_deg, :number
  field :pointing_status, :string
  field :pointing_model, :string
  field :pointing_source, :string
  field :pointing_confidence, :number, min: 0.0, max: 1.0
  field :attitude_mode, :string
  field :attitude_target_id, :stable_id
  field :roll_deg, :number
  field :pitch_deg, :number
  field :yaw_deg, :number
  field :attitude_error_deg, :number
  field :attitude_status, :string
  field :attitude_model, :string
  field :attitude_source, :string
  field :attitude_confidence, :number, min: 0.0, max: 1.0
  field :thermal_zone_id, :stable_id
  field :temperature_c, :number
  field :planned_temperature_c, :number
  field :actual_temperature_c, :number
  field :min_operating_temperature_c, :number
  field :max_operating_temperature_c, :number
  field :thermal_margin_c, :number
  field :thermal_status, :string
  field :thermal_model, :string
  field :thermal_source, :string
  field :thermal_confidence, :number, min: 0.0, max: 1.0
  field :eclipse_overlap_fraction, :number, min: 0.0, max: 1.0
  field :eclipse_overlap_s, :number
  field :lighting_condition, :string
  field :lighting_condition_detail, :string
  field :lighting_condition_model, :string
  field :lighting_detail_model, :string
  field :lighting_confidence, :json_term, schema: %{"type" => ["number", "string"]}
  field :link_protocol, :string
  field :frequency_band, :string
  field :modulation, :string
  field :coding_scheme, :string
  field :polarization, :string
  field :data_rate_mbps, :number
  field :data_rate_mb_s, :number
  field :actual_data_rate_mbps, :number
  field :actual_data_rate_mb_s, :number
  field :actual_duration_s, :number
  field :link_margin_db, :number
  field :snr_db, :number
  field :eb_no_db, :number
  field :bit_error_rate, :number, min: 0.0, max: 1.0
  field :packet_loss_rate, :number, min: 0.0, max: 1.0
  field :frame_loss_rate, :number, min: 0.0, max: 1.0
  field :carrier_lock, :boolean
  field :symbol_lock, :boolean
  field :link_quality_status, :string
  field :provider, :string
  field :adapter, :string
  field :adapter_version, :string
  field :external_id, :stable_id
  field :trust_boundary, :string
  field :source, :map
  field :provenance, :map

  field :capacity_fraction, :number, min: 0.0, max: 1.0
  field :station_calendar_provider_id, :stable_id
  field :station_calendar_provider_entry_id, :stable_id
  field :station_calendar_entry_ambiguous, :boolean
  field :station_calendar_ambiguous_entry_count, :integer, min: 0
  field :station_calendar_ambiguous_entry_ids, list_of(:stable_id)
  field :station_calendar_reservation_overlap_count, :integer, min: 0
  field :station_calendar_reservation_ids, list_of(:stable_id)
  field :station_calendar_reservation_expires_at_s, list_of(:number)
  field :station_calendar_reserved_by, list_of(:string)
  field :station_calendar_reservation_statuses, list_of(:string)
  field :station_reservation_expires_at_s, :number
  field :station_availability, :string
  field :station_contention_status, :string
  field :station_calendar_entry_id, :stable_id
  field :station_calendar_directions, list_of(:string)
  field :station_calendar_status, :string
  field :station_calendar_overlap_count, :integer, min: 0
  field :station_calendar_overlap_entry_ids, list_of(:stable_id)
  field :station_calendar_overlap_availabilities, list_of(:string)
  field :station_calendar_trust_boundary_status, :string
  field :station_reservation_id, :stable_id
  field :station_reserved_by, :string
  field :station_reservation_status, :string
  field :station_reservation_match_status, :string
  field :source_station_calendar_entry, :map
  field :source_station_calendar_overlaps, list_of(:map)

  def field_names, do: Enum.map(__spec__().fields, & &1.name)

  @binding ~w(manifest_id handoff_row_id plan_revision)
  @times ~w(actual_starts_at_s actual_ends_at_s)
  def semantic_checks(row, path) do
    bound = Enum.any?(@binding, &Map.has_key?(row, &1))
    provider = Enum.any?(~w(provider adapter adapter_version external_id), &Map.has_key?(row, &1))
    performed = row["status"] in ~w(completed partial failed)
    missing = Enum.find(@binding ++ ["planned_activity_id"], &(!Map.has_key?(row, &1)))
    trust = row["trust_boundary"] || get_in(row, ["provenance", "trust_boundary"])

    cond do
      null_field = Enum.find(Map.keys(row), &(row[&1] in [nil, :null])) ->
        issue(path, null_field, "must not be null")

      Map.has_key?(row, "lighting_confidence") and
          not (is_binary(row["lighting_confidence"]) or is_number(row["lighting_confidence"])) ->
        issue(path, "lighting_confidence", "must be a number or string")

      bound and missing != nil ->
        issue(path, missing, "required for handoff binding")

      bound and row["status"] in ~w(executed delayed) ->
        issue(path, "status", "expected a final execution outcome")

      bound and performed and not is_number(row["actual_starts_at_s"]) ->
        issue(path, "actual_starts_at_s", "required for performed activity")

      bound and performed and not is_number(row["actual_ends_at_s"]) ->
        issue(path, "actual_ends_at_s", "required for performed activity")

      bound and not performed and Enum.any?(@times, &Map.has_key?(row, &1)) ->
        issue(
          path,
          Enum.find(@times, &Map.has_key?(row, &1)),
          "not allowed for unperformed activity"
        )

      is_number(row["actual_starts_at_s"]) and is_number(row["actual_ends_at_s"]) and
          row["actual_ends_at_s"] < row["actual_starts_at_s"] ->
        issue(path, "actual_ends_at_s", "precedes actual start")

      row["status"] == "partial" and is_nil(row["completed_fraction"]) ->
        issue(path, "completed_fraction", "required for partial activity")

      provider and !row["external_id"] ->
        issue(path, "external_id", "is required for provider realized feedback")

      provider and (not is_binary(trust) or trust == "") ->
        issue(
          path,
          "trust_boundary",
          "provider realized feedback requires trust_boundary or provenance.trust_boundary"
        )

      true ->
        []
    end
  end

  defp issue(path, field, reason), do: [Orbital.Artifact.Spec.issue(path <> "." <> field, reason)]
  def validate_row(acc, path, row), do: issues(row, path) ++ acc
end
