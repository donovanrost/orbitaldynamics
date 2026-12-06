defmodule OrbitalDynamics.Activity.PlannedActivitySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "planned_activity.v1",
    family: "planned_activity",
    version: 1,
    nested_contracts: [],
    schema_keywords: [{"anyOf", [%{"required" => ["type"]}, %{"required" => ["activity_type"]}]}]

  field(:id, :stable_id, required: true)
  field(:scenario_id, :stable_id, required: true)
  field(:starts_at_s, :number, required: true)
  field(:ends_at_s, :number, required: true)
  schema_contract_field(required: false)
  field(:type, :string)
  field(:activity_type, :string)
  field(:ground_station_id, :stable_id)
  field(:direction, enum({OrbitalDynamics.Activity, :capabilities, [], :contact_directions}))
  field(:timeline_id, :stable_id)
  field(:spacecraft_id, :stable_id)
  field(:dependency_activity_ids, list_of(:stable_id))
  field(:exclusive_with_timeline_ids, list_of(:stable_id))
  field(:suppressed_activity_types, list_of(:string))
  field(:source_window_id, :stable_id)
  field(:source_window, nested(OrbitalDynamics.Planning.ArtifactFragments.SourceWindow))

  # Facet fields: JSON type and range derive from the `Activity.Facets` table (one source of
  # truth with the constructor validation). Synonyms resolve to their canonical field.
  # `suppressed_activity_types` stays declared below: the table normalizes it as an id list,
  # while the wire format only requires strings.
  @facet_fields [
    :resource_id,
    :resource_source_quality,
    :resource_trust_boundary,
    :resource_trust_boundary_status,
    :resource_provenance,
    :resource_blocking_dimension,
    :fuel_margin,
    :power_margin,
    :storage_margin,
    :downlink_margin,
    :spacecraft_available,
    :payload_available,
    :degraded,
    :mode,
    :product_ids,
    :data_volume_mb,
    :link_protocol,
    :frequency_band,
    :modulation,
    :coding_scheme,
    :polarization,
    :data_rate_mbps,
    :downlink_rate_mbps,
    :data_rate_mb_s,
    :downlink_rate_mb_s,
    :link_margin_db,
    :snr_db,
    :eb_no_db,
    :bit_error_rate,
    :packet_loss_rate,
    :frame_loss_rate,
    :carrier_lock,
    :symbol_lock,
    :link_quality_status,
    :thermal_margin_c,
    :contact_success_factor,
    :contact_success_factor_source,
    :command_success_factor,
    :command_success_factor_source,
    :observation_success_factor,
    :observation_success_factor_source,
    :cloud_cover_fraction,
    :blur_score,
    :maneuver_success_factor,
    :maneuver_success_factor_source
  ]

  for name <- @facet_fields do
    {facet, canonical} = OrbitalDynamics.Activity.Facets.locate(name)
    {kind, _options} = OrbitalDynamics.Activity.Facets.spec(facet, canonical)

    case kind do
      :unit_interval -> field(name, :number, min: 0.0, max: 1.0)
      kind when kind in [:number, :non_neg_number] -> field(name, :number)
      :boolean -> field(name, :boolean)
      :scalar -> field(name, :string)
      kind when kind in [:stable_id, :identifier] -> field(name, :stable_id)
      :map -> field(name, :map)
      :id_list -> field(name, list_of(:stable_id))
      :scalar_list -> field(name, list_of(:string))
    end
  end

  field(:suppressed_activity_types, list_of(:string))

  field :timeline_identity, :object do
    field(:activity_id, :stable_id)
    field(:activity_type, :string)
    field(:scenario_id, :stable_id)
    field(:source_window_id, :stable_id)
    field(:subject_id, :string)
    field(:timeline_id, :stable_id)
  end

  field :execution_uncertainty, :object do
    field(:delta_v_3sigma_km_s, vector(3))
    field(:delta_v_3sigma_magnitude_km_s, :number)
    field(:model, :string)
    field(:source, :string)
    field(:timing_3sigma_s, :number)
  end

  field :scheduler_handoff, :object do
    field(:external_id, :stable_id, required: true)
    field(:activity_type, :string, required: true)
    field(:schema_contract, :string)
  end

  import Orbital.Artifact.PrimitiveValidation,
    only: [
      error: 2,
      expect_field_equals: 6,
      expect_one_of: 5,
      expect_optional_type: 5,
      expect_type: 5,
      require_fields: 4,
      validate_interval: 3
    ]

  import Orbital.Artifact.StableIdValidation, only: [validate_stable_ids: 4]

  @contact_directions ["downlink", "uplink", "command", "tracking", "health_check"]

  # Cross-field checks only: types, required fields, ranges and enums are derived above.
  def semantic_checks(activity, path) do
    []
    |> require_activity_type_alias(path, activity)
    |> validate_stable_ids(path, activity, ["target_id"])
    |> validate_interval(path, activity)
    |> validate_activity_type(path, activity)
    |> validate_timeline_identity(path, activity)
    |> OrbitalDynamics.Contracts.ExecutionMetricContracts.validate_optional_execution_uncertainty(
      path,
      activity,
      "execution_uncertainty"
    )
  end

  defp validate_timeline_identity(
         issues,
         path,
         %{"timeline_identity" => %{} = identity} = activity
       ) do
    identity_path = path <> ".timeline_identity"

    issues
    |> validate_stable_ids(identity_path, identity, ["subject_id"])
    |> expect_field_equals(
      identity_path,
      identity,
      "activity_id",
      activity["id"],
      "must match activity id"
    )
    |> expect_field_equals(
      identity_path,
      identity,
      "scenario_id",
      activity["scenario_id"],
      "must match activity scenario_id"
    )
    |> expect_field_equals(
      identity_path,
      identity,
      "source_window_id",
      activity["source_window_id"],
      "must match activity source_window_id"
    )
    |> expect_field_equals(
      identity_path,
      identity,
      "activity_type",
      effective_activity_type(activity),
      "must match activity type"
    )
  end

  defp validate_timeline_identity(issues, _path, _activity), do: issues

  defp require_activity_type_alias(issues, path, activity) do
    if effective_activity_type(activity),
      do: issues,
      else: [error(path, "must include type or activity_type") | issues]
  end

  defp validate_activity_type(issues, path, activity) do
    case effective_activity_type(activity) do
      "observe" ->
        require_fields(issues, path, activity, ["target_id"])

      "downlink" ->
        issues
        |> require_fields(path, activity, ["ground_station_id"])
        |> expect_one_of(path, activity, "direction", @contact_directions)
        |> expect_type(path, activity, "source_window", :map)
        |> expect_type(path, activity, "scheduler_handoff", :map)
        |> validate_stable_ids(path, activity, ["station_reservation_id"])
        |> expect_optional_type(path, activity, "station_contention_status", :binary)
        |> expect_optional_type(path, activity, "station_reserved_by", :binary)
        |> expect_optional_type(path, activity, "station_reservation_status", :binary)
        |> validate_scheduler_handoff(path, activity["scheduler_handoff"])

      _type ->
        issues
    end
  end

  defp validate_scheduler_handoff(issues, path, %{} = scheduler_handoff) do
    path = path <> ".scheduler_handoff"

    issues
    |> require_fields(path, scheduler_handoff, ["external_id", "activity_type"])
    |> validate_stable_ids(path, scheduler_handoff, ["external_id"])
  end

  defp validate_scheduler_handoff(issues, _path, _scheduler_handoff), do: issues

  defp effective_activity_type(activity) do
    Enum.find_value(["type", "activity_type"], fn key ->
      value = activity[key]
      if is_binary(value) and String.trim(value) != "", do: value
    end)
  end
end
