defmodule OrbitalDynamics.Activity.Facets do
  @moduledoc """
  Field table and engine for the optional activity facets.

  An `OrbitalDynamics.Activity` is a small core (identity, interval, lifecycle,
  dependencies, provenance) plus five facet structs. Every facet field is declared
  once, here, as `name: {kind, options}`; the facet structs, their validation, the
  flat-map codec and the compatibility accessors are all derived from this table.

  Kinds: `:number`, `:non_neg_number`, `:non_neg_integer`, `:unit_interval`,
  `:boolean`, `:scalar`, `:number_or_scalar`, `:identifier`, `:stable_id`, `:map`,
  and the list kinds `:id_list`, `:scalar_list`, `:map_list`, `:non_neg_number_list`
  (default `[]`).

  Options: `aliases:` further input names accepted when decoding a map, in precedence
  order; `synonyms:` the subset of aliases that used to be separate struct fields
  (collapsed into the canonical name, still accepted by `Activity.get/2` and the
  option lists); `noun:` wording for list errors; `nested:` read the value from a
  nested map when the flat key is absent; `named: true` puts the field name in coercion errors.
  """

  alias OrbitalDynamics.Activity.{CollectionInput, IdentifierInput, ScalarInput}

  @table [
    contact: [
      station_availability: {:scalar, [named: true]},
      station_calendar_entry_id: {:stable_id, []},
      station_calendar_provider_id: {:stable_id, []},
      station_calendar_provider_entry_id: {:stable_id, []},
      station_calendar_directions: {:scalar_list, [noun: "direction labels"]},
      station_calendar_status: {:scalar, [named: true]},
      station_calendar_trust_boundary_status: {:scalar, [named: true]},
      source_station_calendar_entry: {:map, [named: true]},
      source_station_calendar_overlaps:
        {:map_list, [noun: "source station-calendar overlap maps"]},
      station_calendar_overlap_count: {:non_neg_integer, []},
      station_calendar_overlap_entry_ids: {:id_list, [noun: "station-calendar entry ids"]},
      station_calendar_overlap_availabilities:
        {:scalar_list, [noun: "station-calendar availability labels"]},
      station_calendar_entry_ambiguous: {:boolean, [named: true]},
      station_calendar_ambiguous_entry_count: {:non_neg_integer, []},
      station_calendar_ambiguous_entry_ids: {:id_list, [noun: "station-calendar entry ids"]},
      station_contention_status: {:scalar, [named: true]},
      station_calendar_reservation_overlap_count: {:non_neg_integer, []},
      station_calendar_reservation_expires_at_s: {:non_neg_number_list, []},
      station_calendar_reservation_ids: {:id_list, [noun: "station reservation ids"]},
      station_calendar_reserved_by: {:scalar_list, [noun: "reservation owner labels"]},
      station_calendar_reservation_statuses: {:scalar_list, [noun: "reservation status labels"]},
      station_reservation_id: {:stable_id, []},
      station_reservation_expires_at_s: {:non_neg_number, []},
      station_reserved_by: {:scalar, [named: true]},
      station_reservation_status: {:scalar, [named: true]},
      station_reservation_match_status: {:scalar, [named: true]},
      capacity_fraction: {:unit_interval, []},
      station_capacity_fraction: {:unit_interval, []},
      capacity_pack_capacity_fraction: {:unit_interval, []},
      command_window_id:
        {:identifier,
         [
           aliases: [:command_window_ref],
           nested: {:command_window, [:id, :window_id, :command_window_id]}
         ]},
      command_window_type:
        {:identifier,
         [
           aliases: [:window_type, :command_window_kind],
           nested: {:command_window, [:type, :window_type, :command_window_type]}
         ]},
      command_window: {:map, []}
    ],
    link: [
      data_volume_mb: {:number, []},
      planned_data_volume_mb:
        {:number, [aliases: [:planned_volume_mb], synonyms: [:planned_volume_mb]]},
      actual_data_volume_mb:
        {:number,
         [
           aliases: [
             :actual_volume_mb,
             :actual_storage_mb,
             :actual_downlink_mb,
             :delivered_data_volume_mb,
             :received_data_volume_mb,
             :delivered_data_mb,
             :received_data_mb
           ],
           synonyms: [:actual_volume_mb, :delivered_data_volume_mb, :received_data_volume_mb]
         ]},
      estimated_data_volume_mb: {:number, []},
      estimated_storage_mb: {:number, []},
      estimated_downlink_mb: {:number, []},
      required_downlink_mb:
        {:number,
         [
           aliases: [
             :target_downlink_mb,
             :downlink_requirement_mb,
             :required_volume_mb,
             :required_data_volume_mb,
             :target_volume_mb,
             :target_data_volume_mb,
             :min_downlink_mb
           ],
           synonyms: [
             :required_volume_mb,
             :required_data_volume_mb,
             :target_downlink_mb,
             :target_volume_mb,
             :target_data_volume_mb
           ]
         ]},
      min_downlink_mb: {:number, []},
      selected_downlink_mb:
        {:number,
         [
           aliases: [:selected_data_volume_mb, :selected_volume_mb],
           synonyms: [:selected_data_volume_mb, :selected_volume_mb]
         ]},
      selected_downlink_shortfall_mb:
        {:number,
         [
           aliases: [:selected_data_volume_shortfall_mb],
           synonyms: [:selected_data_volume_shortfall_mb]
         ]},
      data_volume_shortfall_mb: {:number, []},
      actual_data_volume_shortfall_mb: {:number, []},
      missing_data_volume_mb: {:number, []},
      required_data_volume_gap_mb: {:number, []},
      downlink_requirement_status: {:scalar, []},
      downlink_completion_source: {:scalar, []},
      downlink_completion_sources: {:id_list, [noun: "source ids"]},
      collection_ends_at_s:
        {:number, [aliases: [:collection_end_s, :observation_ends_at_s, :observed_ends_at_s]]},
      planned_delivery_at_s:
        {:number,
         [aliases: [:planned_delivered_at_s, :planned_downlink_at_s, :delivery_due_at_s]]},
      actual_delivery_at_s:
        {:number,
         [
           aliases: [
             :actual_delivered_at_s,
             :delivered_at_s,
             :received_at_s,
             :actual_downlink_at_s
           ]
         ]},
      max_latency_s: {:number, [aliases: [:required_latency_s, :target_latency_s]]},
      planned_latency_s: {:number, []},
      actual_latency_s: {:number, []},
      planned_estimated_throughput_mb: {:number, [aliases: [:estimated_throughput_mb]]},
      actual_throughput_mb:
        {:number,
         [aliases: [:actual_downlink_mb, :delivered_throughput_mb, :received_throughput_mb]]},
      link_protocol: {:scalar, []},
      frequency_band: {:scalar, [aliases: [:rf_band]]},
      modulation: {:scalar, []},
      coding_scheme: {:scalar, []},
      polarization: {:scalar, []},
      data_rate_mbps:
        {:number, [aliases: [:downlink_rate_mbps], synonyms: [:downlink_rate_mbps]]},
      data_rate_mb_s:
        {:number, [aliases: [:downlink_rate_mb_s], synonyms: [:downlink_rate_mb_s]]},
      actual_data_rate_mbps:
        {:number,
         [
           aliases: [:actual_downlink_rate_mbps, :delivered_rate_mbps, :received_rate_mbps],
           synonyms: [:actual_downlink_rate_mbps, :delivered_rate_mbps, :received_rate_mbps]
         ]},
      actual_data_rate_mb_s:
        {:number,
         [
           aliases: [:actual_downlink_rate_mb_s, :delivered_rate_mb_s, :received_rate_mb_s],
           synonyms: [:actual_downlink_rate_mb_s, :delivered_rate_mb_s, :received_rate_mb_s]
         ]},
      actual_duration_s:
        {:number, [aliases: [:actual_contact_duration_s], synonyms: [:actual_contact_duration_s]]},
      contact_duration_s: {:number, []},
      link_margin_db: {:number, [aliases: [:link_margin_d_b]]},
      snr_db: {:number, []},
      eb_no_db: {:number, [aliases: [:ebn0_db, :eb_no_d_b]]},
      bit_error_rate: {:number, [aliases: [:ber]]},
      packet_loss_rate: {:number, []},
      frame_loss_rate: {:number, []},
      carrier_lock: {:boolean, [aliases: [:carrier_locked]]},
      symbol_lock: {:boolean, [aliases: [:symbol_locked]]},
      link_quality_status: {:scalar, [aliases: [:rf_status]]}
    ],
    resource: [
      resource_id: {:identifier, []},
      resource_source_quality: {:scalar, [aliases: [:source_quality]]},
      resource_trust_boundary: {:scalar, [aliases: [:trust_boundary]]},
      resource_trust_boundary_status: {:scalar, [aliases: [:trust_boundary_status]]},
      resource_provenance: {:map, []},
      resource_blocking_dimension: {:scalar, []},
      fuel_margin: {:unit_interval, []},
      power_margin: {:unit_interval, []},
      storage_margin: {:unit_interval, [aliases: [:storage_capacity_margin]]},
      downlink_margin: {:unit_interval, [aliases: [:downlink_capacity_margin]]},
      battery_capacity_wh: {:number, []},
      battery_energy_used_wh: {:number, []},
      battery_energy_generated_wh:
        {:non_neg_number,
         [
           aliases: [
             :energy_generated_wh,
             :estimated_energy_generated_wh,
             :estimated_battery_energy_generated_wh,
             :planned_energy_generated_wh
           ]
         ]},
      battery_state_of_charge: {:unit_interval, [aliases: [:battery_soc]]},
      spacecraft_available: {:boolean, [aliases: [:spacecraft_available?]]},
      payload_available: {:boolean, [aliases: [:payload_available?]]},
      antenna_available: {:boolean, [aliases: [:antenna_available?]]},
      degraded: {:boolean, [aliases: [:degraded?]]},
      mode: {:scalar, []},
      incompatible_activity_types: {:id_list, [noun: "activity types"]},
      suppressed_activity_types: {:id_list, [noun: "activity types"]}
    ],
    observation: [
      collection_id: {:identifier, [aliases: [:collection]]},
      product_id: {:identifier, [aliases: [:data_product_id]]},
      product_ids: {:id_list, [aliases: [:data_product_ids], noun: "product ids"]},
      payload_id: {:identifier, [aliases: [:payload]]},
      instrument_id: {:identifier, [aliases: [:instrument]]},
      target_priority: {:number, [aliases: [:priority]]},
      target_priority_source: {:scalar, []},
      target_priority_objective_ids: {:id_list, [noun: "objective ids"]},
      target_priority_objective_type: {:scalar, []},
      observation_objective_count: {:non_neg_integer, []},
      observation_objective_ids: {:id_list, [noun: "objective ids"]},
      observation_objective_source: {:scalar, []},
      observation_objective_types: {:scalar_list, [noun: "objective types"]},
      contact_success: {:boolean, []},
      contact_result: {:scalar, []},
      contact_success_factor: {:number, []},
      contact_success_factor_source: {:scalar, []},
      command_success: {:boolean, []},
      command_result: {:scalar, []},
      command_success_factor: {:number, []},
      command_success_factor_source: {:scalar, []},
      observation_success: {:boolean, []},
      observation_result: {:scalar, []},
      observation_success_factor: {:number, []},
      observation_success_factor_source: {:scalar, []},
      image_quality_score: {:number, [aliases: [:product_quality_score, :quality_score]]},
      image_quality_status: {:scalar, [aliases: [:product_quality_status, :quality_status]]},
      image_quality_source: {:scalar, [aliases: [:product_quality_source, :quality_source]]},
      cloud_cover_fraction: {:number, [aliases: [:cloud_fraction, :cloud_cover]]},
      blur_score: {:number, [aliases: [:image_blur_score, :sharpness_loss_fraction]]},
      maneuver_success: {:boolean, []},
      maneuver_result: {:scalar, []},
      maneuver_success_factor: {:number, []},
      maneuver_success_factor_source: {:scalar, []},
      feedback_weight: {:number, []},
      feedback_weight_source: {:scalar, []},
      collection_latency_objective_count: {:non_neg_integer, []},
      collection_latency_objective_ids: {:id_list, [noun: "objective ids"]},
      collection_latency_objective_source: {:scalar, []},
      collection_latency_objective_types: {:scalar_list, [noun: "objective types"]}
    ],
    thermal_pointing: [
      pointing_mode: {:scalar, [aliases: [:attitude_mode], synonyms: [:attitude_mode]]},
      pointing_target_id:
        {:identifier, [aliases: [:attitude_target_id], synonyms: [:attitude_target_id]]},
      boresight_axis: {:scalar, [aliases: [:sensor_axis]]},
      off_nadir_angle_deg: {:number, [aliases: [:look_angle_deg]]},
      slew_angle_deg: {:number, []},
      slew_rate_deg_s: {:number, []},
      pointing_error_deg:
        {:number, [aliases: [:attitude_error_deg], synonyms: [:attitude_error_deg]]},
      pointing_status: {:scalar, [aliases: [:attitude_status], synonyms: [:attitude_status]]},
      pointing_model: {:scalar, [aliases: [:attitude_model], synonyms: [:attitude_model]]},
      pointing_source: {:scalar, [aliases: [:attitude_source], synonyms: [:attitude_source]]},
      pointing_confidence:
        {:number, [aliases: [:attitude_confidence], synonyms: [:attitude_confidence]]},
      roll_deg: {:number, []},
      pitch_deg: {:number, []},
      yaw_deg: {:number, []},
      thermal_zone_id: {:identifier, [aliases: [:thermal_component_id, :thermal_node_id]]},
      temperature_c: {:number, [aliases: [:temp_c]]},
      planned_temperature_c:
        {:number,
         [aliases: [:planned_temp_c, :predicted_temperature_c, :estimated_temperature_c]]},
      actual_temperature_c:
        {:number, [aliases: [:actual_temp_c, :measured_temperature_c, :measured_temp_c]]},
      min_operating_temperature_c:
        {:number, [aliases: [:minimum_operating_temperature_c, :min_temperature_c]]},
      max_operating_temperature_c:
        {:number, [aliases: [:maximum_operating_temperature_c, :max_temperature_c]]},
      thermal_margin_c: {:number, [aliases: [:temperature_margin_c]]},
      thermal_status: {:scalar, [aliases: [:temperature_status]]},
      thermal_model: {:scalar, [aliases: [:temperature_model]]},
      thermal_source: {:scalar, [aliases: [:temperature_source]]},
      thermal_confidence: {:number, [aliases: [:temperature_confidence]]},
      eclipse_overlap_fraction: {:number, [aliases: [:eclipse_fraction, :eclipsed_fraction]]},
      eclipse_overlap_s: {:number, [aliases: [:eclipse_overlap_seconds]]},
      lighting_condition: {:scalar, [aliases: [:lighting_status]]},
      lighting_condition_detail: {:scalar, [aliases: [:lighting_detail]]},
      lighting_condition_model: {:scalar, [aliases: [:lighting_model]]},
      lighting_detail_model: {:scalar, [aliases: [:lighting_detail_source]]},
      lighting_confidence: {:number_or_scalar, [aliases: [:lighting_confidence_label]]}
    ]
  ]

  @facets Keyword.keys(@table)
  @list_kinds [:id_list, :scalar_list, :map_list, :non_neg_number_list]
  @modules %{
    contact: OrbitalDynamics.Activity.Contact,
    link: OrbitalDynamics.Activity.Link,
    resource: OrbitalDynamics.Activity.Resource,
    observation: OrbitalDynamics.Activity.Observation,
    thermal_pointing: OrbitalDynamics.Activity.ThermalPointing
  }
  @index (for {facet, fields} <- @table,
              {name, {_kind, opts}} <- fields,
              key <- [name | Keyword.get(opts, :synonyms, [])],
              into: %{} do
            {key, {facet, name}}
          end)

  @doc "Facet keys on the `Activity` struct, in declaration order."
  def facets, do: @facets

  @doc "The struct module of a facet."
  def module(facet), do: Map.fetch!(@modules, facet)

  @doc "Canonical field names of a facet."
  def fields(facet), do: @table |> Keyword.fetch!(facet) |> Keyword.keys()

  @doc "Struct defaults of a facet (`[]` for list kinds, `nil` otherwise)."
  def defaults(facet) do
    for {name, {kind, _opts}} <- Keyword.fetch!(@table, facet), do: {name, default(kind)}
  end

  @doc "Declared `{kind, options}` of a canonical field."
  def spec(facet, name), do: @table |> Keyword.fetch!(facet) |> Keyword.fetch!(name)

  @doc "Maps a flat field name (canonical or collapsed synonym) to `{facet, canonical}`."
  def locate(name), do: Map.get(@index, name)

  @doc "Every flat name the compatibility layer accepts, canonical and synonym."
  def flat_names do
    for {_facet, fields} <- @table,
        {name, {_kind, opts}} <- fields,
        key <- [name | Keyword.get(opts, :synonyms, [])],
        do: key
  end

  @doc "Collapsed synonym table as `{synonym, canonical}` pairs."
  def synonyms do
    for {facet, fields} <- @table,
        {name, {_kind, opts}} <- fields,
        synonym <- Keyword.get(opts, :synonyms, []),
        do: {synonym, name, facet}
  end

  @doc """
  Input names a canonical field is read from when decoding a map: the field itself
  followed by its aliases, in precedence order.
  """
  def source_names(facet, name) do
    {_kind, opts} = spec(facet, name)
    [name | Keyword.get(opts, :aliases, [])]
  end

  @doc "Builds a validated facet struct from canonical (or synonym) keyword options."
  def build!(facet, opts) do
    values =
      for {name, {kind, field_opts}} <- Keyword.fetch!(@table, facet) do
        value = first_present(opts, [name | Keyword.get(field_opts, :synonyms, [])])
        {name, check!(kind, value, name, field_opts)}
      end

    struct!(module(facet), values)
  end

  @doc """
  Reads one facet's fields out of an atom- or string-keyed map, coercing each
  value (numeric strings, `"true"`, comma lists) and returning canonical options.
  """
  def decode!(facet, source) do
    for {name, {kind, field_opts}} <- Keyword.fetch!(@table, facet),
        {:ok, value} <- [present(source_value(source, name, field_opts))] do
      {name, coerce!(kind, value, name, field_opts)}
    end
  end

  @doc "Flat atom-keyed map of a facet's set fields (nil and empty lists omitted)."
  def to_flat(facet, %{} = struct) do
    for {name, {kind, _opts}} <- Keyword.fetch!(@table, facet),
        value <- [Map.fetch!(struct, name)],
        not is_nil(value),
        not (value == [] and kind in @list_kinds),
        into: %{},
        do: {name, value}
  end

  @doc "Reads a field of a facet struct by flat name, raising `KeyError` when unknown."
  def fetch!(%{} = struct, name), do: Map.fetch!(struct, name)

  defp present(nil), do: :error
  defp present(value), do: {:ok, value}

  defp default(kind) when kind in @list_kinds, do: []
  defp default(_kind), do: nil

  defp first_present(opts, names), do: first_non_nil(names, &Keyword.get(opts, &1))

  defp first_non_nil(names, fun) do
    Enum.reduce_while(names, nil, fn name, nil ->
      case fun.(name) do
        nil -> {:cont, nil}
        value -> {:halt, value}
      end
    end)
  end

  defp source_value(source, name, field_opts) do
    names = [name | Keyword.get(field_opts, :aliases, [])]

    with nil <- first_non_nil(names, &map_field(source, &1)),
         {parent, keys} <- Keyword.get(field_opts, :nested),
         %{} = nested <- map_field(source, parent) do
      first_non_nil(keys, &map_field(nested, &1))
    else
      value -> value
    end
  end

  @doc false
  def map_field(map, key) when is_atom(key) do
    case Map.fetch(map, key) do
      {:ok, nil} -> Map.get(map, Atom.to_string(key))
      {:ok, value} -> value
      :error -> Map.get(map, Atom.to_string(key))
    end
  end

  # Validation of constructor options (values must already have the declared shape).
  defp check!(kind, nil, _name, _opts), do: default(kind)

  defp check!(:number, value, name, _opts),
    do: ensure!(ScalarInput.optional_number?(value), value, name, "nil or a number")

  defp check!(:non_neg_number, value, name, _opts),
    do:
      ensure!(
        ScalarInput.optional_non_negative_number?(value),
        value,
        name,
        "nil or a non-negative number"
      )

  defp check!(:non_neg_integer, value, name, _opts),
    do:
      ensure!(
        ScalarInput.optional_non_negative_integer?(value),
        value,
        name,
        "nil or a non-negative integer"
      )

  defp check!(:unit_interval, value, name, _opts),
    do:
      ensure!(
        ScalarInput.optional_unit_interval?(value),
        value,
        name,
        "nil or between 0.0 and 1.0"
      )

  defp check!(:boolean, value, name, _opts),
    do: ensure!(ScalarInput.optional_boolean?(value), value, name, "nil or a boolean")

  defp check!(:scalar, value, name, _opts),
    do: ensure!(ScalarInput.optional_scalar?(value), value, name, "nil, a string, or an atom")

  defp check!(:number_or_scalar, value, name, _opts),
    do:
      ensure!(
        ScalarInput.optional_number_or_scalar?(value),
        value,
        name,
        "nil, a number, a string, or an atom"
      )

  defp check!(:identifier, value, name, _opts),
    do:
      ensure!(not IdentifierInput.invalid_identifier?(value), value, name, "nil or an identifier")

  defp check!(:stable_id, value, name, _opts),
    do:
      ensure!(
        IdentifierInput.optional_stable_identifier?(value),
        value,
        name,
        "nil or a stable identifier"
      )

  defp check!(:map, value, name, _opts),
    do: ensure!(is_map(value), value, name, "nil or a map")

  defp check!(:id_list, value, name, opts),
    do: IdentifierInput.id_list_input!(value, name, Keyword.fetch!(opts, :noun))

  defp check!(:scalar_list, value, name, opts),
    do: CollectionInput.scalar_list_input!(value, name, Keyword.fetch!(opts, :noun))

  defp check!(:map_list, value, name, opts),
    do: CollectionInput.map_list_input!(value, name, Keyword.fetch!(opts, :noun))

  defp check!(:non_neg_number_list, value, name, _opts),
    do: CollectionInput.non_negative_number_list_input!(value, name)

  defp ensure!(true, value, _name, _expected), do: value

  defp ensure!(false, _value, name, expected),
    do: raise(ArgumentError, "#{name} must be #{expected}")

  # Coercion of map input (JSON-ish values) before validation.
  defp coerce!(:number, value, _name, _opts), do: ScalarInput.optional_number!(value)

  defp coerce!(:non_neg_number, value, name, _opts),
    do: ScalarInput.optional_non_negative_number!(value, name)

  defp coerce!(:non_neg_integer, value, name, _opts),
    do: ScalarInput.optional_non_negative_integer!(value, name)

  defp coerce!(:unit_interval, value, name, _opts),
    do: ScalarInput.optional_unit_interval!(value, name)

  defp coerce!(:boolean, value, name, opts) do
    if opts[:named],
      do: ScalarInput.optional_boolean!(value, name),
      else: ScalarInput.optional_boolean!(value)
  end

  defp coerce!(:scalar, value, name, opts) do
    if opts[:named],
      do: ScalarInput.optional_scalar!(value, name),
      else: ScalarInput.optional_scalar!(value)
  end

  defp coerce!(:number_or_scalar, value, _name, _opts),
    do: ScalarInput.optional_number_or_scalar!(value)

  defp coerce!(:identifier, value, _name, _opts), do: IdentifierInput.optional_identifier!(value)

  defp coerce!(:stable_id, value, name, _opts),
    do: IdentifierInput.optional_stable_identifier!(value, name)

  defp coerce!(:map, value, name, opts) do
    if opts[:named],
      do: CollectionInput.optional_map!(value, name),
      else: CollectionInput.optional_map!(value)
  end

  defp coerce!(kind, value, name, opts) when kind in @list_kinds,
    do: check!(kind, value, name, opts)
end
