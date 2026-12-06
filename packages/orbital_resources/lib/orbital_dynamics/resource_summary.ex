defmodule OrbitalDynamics.ResourceSummary do
  @moduledoc """
  Thin planning-grade spacecraft resource summary.

  This is not a subsystem simulator. It normalizes externally supplied resource
  state into deterministic artifact rows that planners can score and the scheduler can
  inspect without implying higher fidelity than the source supports.
  """

  alias Orbital.Artifact.Encoding

  @enforce_keys [:spacecraft_id]
  @derived_margin_tolerance 1.0e-9
  @stable_id_pattern ~r/^[A-Za-z0-9][A-Za-z0-9._:@-]*$/
  @availability_value_aliases %{
    "payload_available" => ["payload_available?"],
    "antenna_available" => ["antenna_available?"],
    "spacecraft_available" => ["spacecraft_available?", "spacecraft_availability"]
  }
  @availability_status_aliases %{
    "payload_available" => ["payload_status"],
    "antenna_available" => ["antenna_status"],
    "spacecraft_available" => ["spacecraft_status"]
  }
  @resource_availability_aliases Map.new(@availability_value_aliases, fn {field, aliases} ->
                                   {field,
                                    aliases ++ Map.fetch!(@availability_status_aliases, field)}
                                 end)
  @resource_degraded_aliases ["degraded?"]
  @all_margin_aliases %{
    "storage_margin" => ["storage_capacity_margin"],
    "downlink_margin" => ["downlink_capacity_margin"],
    "battery_state_of_charge" => ["battery_soc"]
  }
  @resource_margin_aliases Map.drop(@all_margin_aliases, ["battery_state_of_charge"])
  @resource_unit_interval_aliases Map.take(@all_margin_aliases, ["battery_state_of_charge"])
  @battery_energy_generated_aliases [
    "energy_generated_wh",
    "estimated_energy_generated_wh",
    "estimated_battery_energy_generated_wh",
    "planned_energy_generated_wh"
  ]
  @source_quality_paths [
    ["resource_source_quality"],
    ["provenance", "source_quality"],
    ["provenance", "resource_source_quality"],
    ["provenance", "quality"]
  ]
  @trust_boundary_paths [
    ["resource_trust_boundary"],
    ["provenance", "trust_boundary"],
    ["provenance", "resource_trust_boundary"]
  ]
  @spacecraft_stable_identity_fields ~w(
    spacecraft_id
    satellite_id
    spacecraft.spacecraft_id
    spacecraft.satellite_id
    spacecraft.id
    satellite.spacecraft_id
    satellite.satellite_id
    satellite.id
  )
  @availability_true_tokens ~w(true yes y available nominal operational enabled 1)
  @availability_false_tokens ~w(false no n unavailable offline down outage maintenance disabled 0)
  @station_calendar_direction_aliases %{
    "cmd" => "command",
    "commanding" => "command",
    "commands" => "command",
    "sband_command" => "command",
    "s_band_command" => "command",
    "uplink" => "command",
    "up" => "command",
    "up_link" => "command",
    "dl" => "downlink",
    "down" => "downlink",
    "downlinking" => "downlink",
    "down_link" => "downlink",
    "x_band_downlink" => "downlink",
    "track" => "tracking",
    "track_ing" => "tracking",
    "tracking_pass" => "tracking",
    "health" => "health_check",
    "healthcheck" => "health_check",
    "health_check_window" => "health_check"
  }
  @resource_activity_type_aliases Map.put(
                                    @station_calendar_direction_aliases,
                                    "uplink_command",
                                    "command"
                                  )
  defstruct [
    :spacecraft_id,
    :mode,
    :fuel_margin,
    :power_margin,
    :battery_capacity_wh,
    :battery_energy_used_wh,
    :battery_energy_generated_wh,
    :battery_state_of_charge,
    :thermal_margin_c,
    :storage_capacity_mb,
    :storage_used_mb,
    :storage_margin,
    :downlink_capacity_mb,
    :downlink_margin,
    :spacecraft_available?,
    :source_quality,
    :trust_boundary,
    :suppressed_activity_types,
    :incompatible_activity_types,
    payload_available?: true,
    antenna_available?: true,
    degraded?: false,
    assumptions: %{},
    provenance: %{}
  ]

  @doc """
  Declares the planning-grade resource model and known limits.
  """
  def capabilities do
    %{
      product: :resource_summary,
      model: :externally_supplied_planning_resource_summary,
      validation_level: :assumption_declared,
      units: %{
        storage_capacity_mb: :megabytes,
        storage_used_mb: :megabytes,
        downlink_capacity_mb: :megabytes,
        battery_capacity_wh: :watt_hours,
        battery_energy_used_wh: :watt_hours,
        battery_energy_generated_wh: :watt_hours,
        thermal_margin_c: :celsius,
        margins: :unit_interval
      },
      known_limits: [
        :no_subsystem_simulation,
        :no_resource_time_propagation,
        :no_continuous_resource_time_propagation,
        :selected_activity_battery_projection_uses_declared_energy_only,
        :battery_state_of_charge_is_externally_supplied_or_derived_summary,
        :no_link_budget_model,
        :source_quality_is_declared_or_inferred_from_provenance
      ],
      source_quality_aliases: [
        "source_quality",
        "resource_source_quality",
        "provenance.source_quality",
        "provenance.resource_source_quality",
        "provenance.quality"
      ],
      trust_boundary_aliases: [
        "trust_boundary",
        "resource_trust_boundary",
        "provenance.trust_boundary",
        "provenance.resource_trust_boundary"
      ],
      spacecraft_stable_identity_fields: @spacecraft_stable_identity_fields,
      resource_availability_aliases: @resource_availability_aliases,
      resource_degraded_aliases: @resource_degraded_aliases,
      resource_margin_aliases: @resource_margin_aliases,
      resource_unit_interval_aliases: @resource_unit_interval_aliases,
      battery_energy_generated_aliases: @battery_energy_generated_aliases,
      resource_availability_true_tokens: @availability_true_tokens,
      resource_availability_false_tokens: @availability_false_tokens,
      resource_activity_type_aliases: @resource_activity_type_aliases,
      activity_type_list_fields: [
        "suppressed_activity_types",
        "incompatible_activity_types"
      ],
      row_semantics: [
        :spacecraft_stable_identity_fields,
        :resource_source_quality_aliases,
        :resource_trust_boundary_aliases,
        :resource_activity_type_list_fields,
        :resource_availability_aliases,
        :resource_availability_status_tokens,
        :resource_degraded_aliases,
        :resource_margin_aliases,
        :resource_unit_interval_aliases,
        :battery_energy_generated_aliases,
        :resource_activity_type_aliases,
        :selected_activity_resource_roll_forward,
        :resource_summary_roll_forward_selected_activity_storage_aliases,
        :resource_summary_roll_forward_selected_activity_downlink_aliases,
        :resource_summary_roll_forward_selected_activity_battery_aliases,
        :resource_summary_roll_forward_subsystem_model_capability_refs,
        :resource_summary_roll_forward_flow_status_values,
        :resource_summary_roll_forward_pressure_status_values,
        :resource_summary_roll_forward_pressure_type_values,
        :resource_summary_roll_forward_pressure_direction_and_capacity_maps,
        :resource_summary_roll_forward_battery_flow_evidence,
        :resource_summary_roll_forward_resource_effect_status_values,
        :resource_summary_roll_forward_ignored_effect_reason_families,
        :thin_selected_activity_roll_forward_contract
      ]
    }
  end

  @doc """
  The alias and token tables shared by every normalization of resource summary input.
  """
  def alias_tables do
    %{
      availability_aliases: @resource_availability_aliases,
      degraded_aliases: @resource_degraded_aliases,
      margin_aliases: @all_margin_aliases,
      source_quality_paths: @source_quality_paths,
      trust_boundary_paths: @trust_boundary_paths,
      availability_true_tokens: @availability_true_tokens,
      availability_false_tokens: @availability_false_tokens,
      station_calendar_direction_aliases: @station_calendar_direction_aliases,
      activity_type_aliases: @resource_activity_type_aliases
    }
  end

  @doc """
  Builds a summary from string-keyed or atom-keyed map data.
  """
  def from_map!(source) when is_map(source) do
    source =
      source
      |> Encoding.stringify_keys(keys_only: true)
      |> put_spacecraft_alias()

    spacecraft_id =
      source
      |> required!("spacecraft_id")
      |> normalize_spacecraft_id!()

    battery_capacity_wh =
      non_negative_number_or_nil(source["battery_capacity_wh"], "battery_capacity_wh")

    battery_energy_used_wh =
      non_negative_number_or_nil(source["battery_energy_used_wh"], "battery_energy_used_wh")

    battery_energy_generated_wh =
      source
      |> field_or_alias_value("battery_energy_generated_wh", @battery_energy_generated_aliases)
      |> non_negative_number_or_nil("battery_energy_generated_wh")

    storage_capacity_mb =
      non_negative_number_or_nil(source["storage_capacity_mb"], "storage_capacity_mb")

    storage_used_mb = non_negative_number_or_nil(source["storage_used_mb"], "storage_used_mb")

    battery_state_of_charge =
      margin_or_derived(
        field_or_alias_value(
          source,
          "battery_state_of_charge",
          @resource_unit_interval_aliases["battery_state_of_charge"]
        ),
        battery_capacity_wh,
        battery_energy_used_wh,
        "battery_state_of_charge"
      )

    %__MODULE__{
      spacecraft_id: spacecraft_id,
      mode: source["mode"],
      fuel_margin: margin_or_nil(source["fuel_margin"], "fuel_margin"),
      power_margin:
        margin_or_nil(source["power_margin"] || battery_state_of_charge, "power_margin"),
      battery_capacity_wh: battery_capacity_wh,
      battery_energy_used_wh: battery_energy_used_wh,
      battery_energy_generated_wh: battery_energy_generated_wh,
      battery_state_of_charge: battery_state_of_charge,
      thermal_margin_c: number_or_nil(source["thermal_margin_c"], "thermal_margin_c"),
      storage_capacity_mb: storage_capacity_mb,
      storage_used_mb: storage_used_mb,
      storage_margin:
        margin_or_derived(
          field_or_alias_value(
            source,
            "storage_margin",
            @resource_margin_aliases["storage_margin"]
          ),
          storage_capacity_mb,
          storage_used_mb,
          "storage_margin"
        ),
      downlink_capacity_mb:
        non_negative_number_or_nil(source["downlink_capacity_mb"], "downlink_capacity_mb"),
      downlink_margin:
        margin_alias(source, "downlink_margin", @resource_margin_aliases["downlink_margin"]),
      spacecraft_available?:
        optional_boolean_alias(
          source,
          "spacecraft_available",
          Map.fetch!(@resource_availability_aliases, "spacecraft_available")
        ),
      source_quality: source_quality(source),
      trust_boundary: trust_boundary(source),
      suppressed_activity_types:
        activity_type_list_or_nil(
          source["suppressed_activity_types"],
          "suppressed_activity_types"
        ),
      incompatible_activity_types:
        activity_type_list_or_nil(
          source["incompatible_activity_types"],
          "incompatible_activity_types"
        ),
      payload_available?:
        boolean_alias(
          source,
          "payload_available",
          Map.fetch!(@resource_availability_aliases, "payload_available"),
          true
        ),
      antenna_available?:
        boolean_alias(
          source,
          "antenna_available",
          Map.fetch!(@resource_availability_aliases, "antenna_available"),
          true
        ),
      degraded?:
        boolean_alias(
          source,
          "degraded",
          @resource_degraded_aliases,
          source["mode"] in ["degraded", "degraded_mode"]
        ),
      assumptions: map_or_empty(source["assumptions"], "assumptions"),
      provenance: map_or_empty(source["provenance"], "provenance")
    }
  end

  def from_map!(_source), do: raise(ArgumentError, "resource summary must be a map")

  defp put_spacecraft_alias(%{} = source) do
    case spacecraft_identity_value(Map.get(source, "spacecraft_id")) ||
           spacecraft_identity_value(Map.get(source, "satellite_id")) ||
           nested_spacecraft_id(source) do
      value when value in [nil, ""] -> source
      value -> Map.put(source, "spacecraft_id", value)
    end
  end

  defp nested_spacecraft_id(source) do
    Enum.find_value(["spacecraft", "satellite"], fn field ->
      spacecraft_identity_value(Map.get(source, field))
    end)
  end

  defp spacecraft_identity_value(%{} = spacecraft) do
    Enum.find_value(["spacecraft_id", "satellite_id", "id"], fn field ->
      spacecraft_identity_value(Map.get(spacecraft, field))
    end)
  end

  defp spacecraft_identity_value(value) when is_atom(value) and not is_nil(value),
    do: Atom.to_string(value)

  defp spacecraft_identity_value(value) when is_integer(value), do: Integer.to_string(value)

  defp spacecraft_identity_value(value), do: value

  defp normalize_spacecraft_id!(spacecraft_id) do
    if Encoding.stable_id_string?(spacecraft_id) do
      spacecraft_id
    else
      raise ArgumentError,
            "spacecraft_id must be a stable ID matching #{@stable_id_pattern.source}"
    end
  end

  @doc """
  Converts one or more summaries to JSON-serializable maps.
  """
  def to_map(%__MODULE__{} = summary) do
    spacecraft_id =
      summary.spacecraft_id
      |> spacecraft_identity_value()
      |> normalize_spacecraft_id!()

    %{
      "schema_contract" => "resource_summary.v1",
      "spacecraft_id" => spacecraft_id,
      "mode" => summary.mode,
      "fuel_margin" => summary.fuel_margin,
      "power_margin" => summary.power_margin,
      "battery_capacity_wh" => summary.battery_capacity_wh,
      "battery_energy_used_wh" => summary.battery_energy_used_wh,
      "battery_energy_generated_wh" => summary.battery_energy_generated_wh,
      "battery_state_of_charge" => summary.battery_state_of_charge,
      "thermal_margin_c" => summary.thermal_margin_c,
      "storage_capacity_mb" => summary.storage_capacity_mb,
      "storage_used_mb" => summary.storage_used_mb,
      "storage_margin" => summary.storage_margin,
      "downlink_capacity_mb" => summary.downlink_capacity_mb,
      "downlink_margin" => summary.downlink_margin,
      "spacecraft_available" => summary.spacecraft_available?,
      "source_quality" => summary.source_quality,
      "trust_boundary" => summary.trust_boundary,
      "suppressed_activity_types" => summary.suppressed_activity_types,
      "incompatible_activity_types" => summary.incompatible_activity_types,
      "payload_available" => summary.payload_available?,
      "antenna_available" => summary.antenna_available?,
      "degraded" => summary.degraded?,
      "assumptions" => summary.assumptions,
      "provenance" => summary.provenance
    }
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end

  def to_maps(summaries) when is_list(summaries) do
    Enum.map(summaries, fn
      %__MODULE__{} = summary -> to_map(summary)
      %{} = summary -> summary |> from_map!() |> to_map()
    end)
  end

  defp required!(map, key) do
    case Map.get(map, key) do
      value when value in [nil, ""] -> raise ArgumentError, "#{key} is required"
      value -> value
    end
  end

  defp margin_or_nil(nil, _field), do: nil

  defp margin_or_nil(value, field) do
    case Encoding.numeric_or_nil(value) do
      value when is_number(value) and value >= 0.0 and value <= 1.0 ->
        value

      value when is_number(value) ->
        raise ArgumentError, "#{field} must be between 0 and 1"

      _value ->
        raise ArgumentError, "#{field} must be numeric"
    end
  end

  defp field_or_alias_value(source, key, aliases) do
    if Map.has_key?(source, key) do
      Map.get(source, key)
    else
      case Enum.find(aliases, &Map.has_key?(source, &1)) do
        nil -> nil
        alias_key -> Map.get(source, alias_key)
      end
    end
  end

  defp margin_alias(source, key, aliases) do
    source
    |> field_or_alias_value(key, aliases)
    |> margin_or_nil(key)
  end

  defp margin_or_derived(nil, capacity, used, _field)
       when is_number(capacity) and capacity > 0 and is_number(used) do
    derived_margin(capacity, used)
  end

  defp margin_or_derived(value, capacity, used, field) do
    value
    |> margin_or_nil(field)
    |> validate_derived_margin!(capacity, used, field)
  end

  defp validate_derived_margin!(margin, capacity, used, field)
       when is_number(margin) and is_number(capacity) and capacity > 0 and is_number(used) do
    expected = derived_margin(capacity, used)

    if abs(margin - expected) <= @derived_margin_tolerance do
      margin
    else
      raise ArgumentError, "#{field} must match capacity and used values"
    end
  end

  defp validate_derived_margin!(margin, _capacity, _used, _field), do: margin

  defp derived_margin(capacity, used), do: max((capacity - used) / capacity, 0.0)

  defp non_negative_number_or_nil(nil, _field), do: nil

  defp non_negative_number_or_nil(value, field) do
    case Encoding.numeric_or_nil(value) do
      value when is_number(value) and value >= 0.0 ->
        value

      value when is_number(value) ->
        raise ArgumentError, "#{field} must be non-negative"

      _value ->
        raise ArgumentError, "resource numeric fields must be numeric"
    end
  end

  defp number_or_nil(nil, _field), do: nil

  defp number_or_nil(value, field) do
    case Encoding.numeric_or_nil(value) do
      value when is_number(value) ->
        value

      _value ->
        raise ArgumentError, "#{field} must be numeric"
    end
  end

  defp source_quality(source) do
    explicit_quality =
      source["source_quality"] ||
        source["resource_source_quality"] ||
        get_in(source, ["provenance", "source_quality"]) ||
        get_in(source, ["provenance", "resource_source_quality"]) ||
        get_in(source, ["provenance", "quality"])

    case explicit_quality do
      value when is_binary(value) and value != "" ->
        value

      nil ->
        infer_source_quality(
          get_in(source, ["provenance", "source"]) || get_in(source, ["provenance", "system"])
        )

      _value ->
        raise ArgumentError, "source_quality must be a string"
    end
  end

  defp infer_source_quality(source) when source in [nil, ""], do: "unknown"

  defp infer_source_quality(source) when is_binary(source) do
    cond do
      source in [
        "scheduler_handoff_snapshot",
        "operator_import",
        "operator_planning_input",
        "operator_summary",
        "ops",
        "ops_snapshot"
      ] ->
        "operator_supplied"

      String.contains?(source, "simulat") ->
        "simulated"

      true ->
        "declared"
    end
  end

  defp infer_source_quality(_source), do: "unknown"

  defp trust_boundary(source) do
    case source["trust_boundary"] ||
           source["resource_trust_boundary"] ||
           get_in(source, ["provenance", "trust_boundary"]) ||
           get_in(source, ["provenance", "resource_trust_boundary"]) do
      nil -> nil
      boundary when is_binary(boundary) and boundary != "" -> boundary
      _value -> raise ArgumentError, "trust_boundary must be a non-empty string"
    end
  end

  defp activity_type_list_or_nil(nil, _field), do: nil

  defp activity_type_list_or_nil(value, field) do
    value
    |> List.wrap()
    |> Enum.flat_map(&activity_type_list_entry(&1, field))
    |> Enum.reject(&(&1 == ""))
    |> Enum.uniq()
  end

  defp activity_type_list_entry(nil, _field), do: []

  defp activity_type_list_entry(value, field) when is_binary(value) do
    value
    |> String.split(",", trim: true)
    |> Enum.map(&normalize_activity_type_token/1)
    |> Enum.reject(&(&1 == ""))
    |> case do
      [] -> raise ArgumentError, "#{field} entries must be non-empty strings"
      values -> values
    end
  end

  defp activity_type_list_entry(value, field) when is_atom(value) do
    value
    |> Atom.to_string()
    |> activity_type_list_entry(field)
  end

  defp activity_type_list_entry(%{} = value, field) do
    value = Encoding.stringify_keys(value)

    entry = value["type"] || value["activity_type"] || value["direction"]

    case entry do
      nil -> raise ArgumentError, "#{field} map entries require type, activity_type, or direction"
      entry -> activity_type_list_entry(entry, field)
    end
  end

  defp activity_type_list_entry(_value, field) do
    raise ArgumentError, "#{field} entries must be strings, atoms, or typed maps"
  end

  defp normalize_activity_type_token(value) do
    value |> canonical_token() |> alias_activity_token()
  end

  defp canonical_token(value) do
    value
    |> to_string()
    |> String.trim()
    |> String.downcase()
    |> String.replace(~r/[\s-]+/, "_")
  end

  defp alias_activity_token(token), do: Map.get(@resource_activity_type_aliases, token, token)

  defp boolean(source, key, default) do
    case Map.get(source, key, default) do
      value when is_boolean(value) -> value
      value when value in [1] -> true
      value when value in [0] -> false
      value when is_binary(value) -> status_boolean(value, key)
      _value -> raise ArgumentError, "#{key} must be a boolean"
    end
  end

  defp boolean_alias(source, key, aliases, default) do
    value =
      if Map.has_key?(source, key) do
        Map.get(source, key)
      else
        case Enum.find(aliases, &Map.has_key?(source, &1)) do
          nil -> default
          alias_key -> Map.get(source, alias_key)
        end
      end

    boolean(%{key => value}, key, default)
  end

  defp optional_boolean_alias(source, key, aliases) do
    value =
      if Map.has_key?(source, key) do
        Map.get(source, key)
      else
        aliases
        |> Enum.find(&Map.has_key?(source, &1))
        |> case do
          nil -> nil
          alias_key -> Map.get(source, alias_key)
        end
      end

    case value do
      nil -> nil
      value when is_boolean(value) -> value
      value when value in [1] -> true
      value when value in [0] -> false
      value when is_binary(value) -> status_boolean(value, key)
      _value -> raise ArgumentError, "#{key} must be a boolean"
    end
  end

  defp status_boolean(value, key) do
    case availability_token(value) do
      nil -> raise ArgumentError, "#{key} must be a boolean"
      boolean -> boolean
    end
  end

  defp availability_token(value) do
    case String.downcase(String.trim(value)) do
      value when value in @availability_true_tokens -> true
      value when value in @availability_false_tokens -> false
      _value -> nil
    end
  end

  defp map_or_empty(nil, _field), do: %{}
  defp map_or_empty(%{} = value, _field), do: Encoding.stringify_keys(value)
  defp map_or_empty(_value, field), do: raise(ArgumentError, "#{field} must be a map")

  # ---- non-raising input normalization (projection boundary) ----

  @doc """
  Normalizes a list of raw `resource_summary.v1` inputs for projection.

  Unlike `from_map!/1` this never raises: malformed, duplicate-scope and
  mixed-wildcard inputs come back as operator-review rows. Returns
  `{review_rows, normalized_summary_maps}`.
  """
  def normalize_inputs(summaries) when is_list(summaries) do
    {invalid_summaries, summaries} =
      summaries
      |> Enum.with_index(1)
      |> Enum.map(&normalize_summary_input/1)
      |> Enum.split_with(&invalid_resource_summary_input?/1)

    {review_summaries, summaries} = split_review_gated_resource_summary_scopes(summaries)
    {invalid_summaries ++ review_summaries, summaries}
  end

  def projection_scope_ids(activity, summaries)
      when is_map(activity) and is_list(summaries) do
    activity = Encoding.stringify_keys(activity)
    {_invalid_summaries, summaries} = normalize_inputs(summaries)
    summary_count = length(summaries)

    summaries
    |> Enum.filter(fn summary ->
      projection_activities(summary, [activity], summary_count) != []
    end)
    |> Enum.map(&projection_spacecraft_id(&1, summary_count))
    |> Enum.uniq()
    |> Enum.sort()
  end

  def projection_scope_ids(_activity, _summaries), do: []

  def projection_activities(%{} = summary, activities, 1) when is_list(activities) do
    if Map.get(summary, "spacecraft_id") in [nil, ""] do
      activities
    else
      projection_activities(summary, activities, :scoped)
    end
  end

  def projection_activities(%{} = summary, activities, _summary_count)
      when is_list(activities) do
    spacecraft_id = summary["spacecraft_id"]

    Enum.filter(activities, fn activity ->
      Map.get(activity, "spacecraft_id") == spacecraft_id or
        Map.get(activity, "scenario_id") == spacecraft_id
    end)
  end

  def projection_spacecraft_id(%{"spacecraft_id" => spacecraft_id}, _summary_count)
      when spacecraft_id not in [nil, ""],
      do: spacecraft_id

  def projection_spacecraft_id(_summary, 1), do: "all_spacecraft"
  def projection_spacecraft_id(_summary, _summary_count), do: "unscoped_resource_summary"

  defp normalize_summary_input({summary, index}) when is_map(summary) do
    summary =
      summary
      |> Encoding.stringify_keys()
      |> normalize_resource_provenance_aliases()
      |> normalize_resource_availability_aliases()
      |> normalize_resource_margin_aliases()
      |> normalize_resource_activity_type_lists()
      |> normalize_resource_summary_numbers()
      |> put_spacecraft_alias()

    case resource_summary_input_issue(summary) do
      nil -> normalize_summary_battery_fields(summary)
      reason -> invalid_resource_summary_input(summary, index, reason)
    end
  end

  defp normalize_summary_input({summary, index}) do
    invalid_resource_summary_input(
      %{"raw_input" => inspect(summary)},
      index,
      "invalid_resource_summary_shape"
    )
  end

  defp resource_summary_input_issue(summary) do
    [
      resource_summary_spacecraft_id_issue(summary),
      resource_summary_non_negative_issue(summary),
      resource_summary_unit_interval_issue(summary),
      resource_summary_derived_margin_issue(summary)
    ]
    |> Enum.find(& &1)
  end

  defp normalize_resource_provenance_aliases(summary) do
    summary
    |> put_resource_provenance_alias("source_quality", @source_quality_paths)
    |> put_resource_provenance_alias("trust_boundary", @trust_boundary_paths)
  end

  defp put_resource_provenance_alias(summary, canonical_field, aliases) do
    cond do
      present_value?(Map.get(summary, canonical_field)) ->
        summary

      alias_value = Enum.find_value(aliases, &resource_provenance_alias_value(summary, &1)) ->
        Map.put(summary, canonical_field, alias_value)

      true ->
        summary
    end
  end

  defp resource_provenance_alias_value(summary, path) when is_list(path) do
    summary
    |> get_in(path)
    |> present_value_or_nil()
  end

  defp resource_provenance_alias_value(summary, field) do
    summary
    |> Map.get(field)
    |> present_value_or_nil()
  end

  defp present_value_or_nil(value), do: if(present_value?(value), do: value, else: nil)
  defp present_value?(value), do: value not in [nil, ""]

  defp resource_summary_spacecraft_id_issue(%{"spacecraft_id" => spacecraft_id})
       when spacecraft_id not in [nil, ""] do
    if Encoding.stable_id?(spacecraft_id), do: nil, else: "invalid_spacecraft_id"
  end

  defp resource_summary_spacecraft_id_issue(_summary), do: nil

  defp resource_summary_non_negative_issue(summary) do
    Enum.find_value(
      ~w(battery_capacity_wh battery_energy_used_wh battery_energy_generated_wh storage_capacity_mb storage_used_mb downlink_capacity_mb),
      fn field ->
        case Map.get(summary, field) do
          value when is_number(value) and value < 0.0 -> "negative_#{field}"
          value when is_number(value) or is_nil(value) -> nil
          _value -> "invalid_#{field}"
        end
      end
    )
  end

  defp resource_summary_unit_interval_issue(summary) do
    Enum.find_value(
      ~w(fuel_margin power_margin battery_state_of_charge storage_margin downlink_margin),
      fn field ->
        case Map.get(summary, field) do
          value when is_number(value) and value >= 0.0 and value <= 1.0 -> nil
          value when is_number(value) -> "invalid_#{field}"
          nil -> nil
          _value -> "invalid_#{field}"
        end
      end
    )
  end

  defp resource_summary_derived_margin_issue(summary) do
    resource_summary_derived_margin_issue(
      summary,
      "battery_state_of_charge",
      "battery_capacity_wh",
      "battery_energy_used_wh"
    ) ||
      resource_summary_derived_margin_issue(
        summary,
        "storage_margin",
        "storage_capacity_mb",
        "storage_used_mb"
      )
  end

  defp resource_summary_derived_margin_issue(summary, margin_field, capacity_field, used_field) do
    margin = Map.get(summary, margin_field)
    capacity = Map.get(summary, capacity_field)
    used = Map.get(summary, used_field)

    if is_number(margin) and is_number(capacity) and capacity > 0 and is_number(used) do
      expected = max((capacity - used) / capacity, 0.0)

      if abs(margin - expected) <= 1.0e-9 do
        nil
      else
        "stale_#{margin_field}"
      end
    end
  end

  defp invalid_resource_summary_input(summary, index, reason) do
    resource_summary_id = invalid_resource_summary_id(summary, index)

    %{
      "id" => "resource_projection:invalid_resource_summary:#{resource_summary_id}",
      "resource_summary_id" => resource_summary_id,
      "spacecraft_id" => Encoding.stable_id_or_nil(summary["spacecraft_id"]),
      "required_operator_action" => "review_invalid_resource_projection_summary",
      "approval_status" => "operator_review_required",
      "review_status" => "operator_review_required",
      "invalid_resource_summary_input" => true,
      "invalid_resource_summary_input_reason" => reason,
      "source_resource_summary" => summary
    }
    |> Encoding.compact_map()
  end

  defp invalid_resource_summary_id(%{"spacecraft_id" => spacecraft_id}, index)
       when spacecraft_id not in [nil, ""] do
    Encoding.stable_id_or_nil(spacecraft_id) || "resource_summary:#{index}"
  end

  defp invalid_resource_summary_id(_summary, index), do: "resource_summary:#{index}"

  defp invalid_resource_summary_input?(%{"invalid_resource_summary_input" => true}), do: true
  defp invalid_resource_summary_input?(_summary), do: false

  defp split_review_gated_resource_summary_scopes(summaries) do
    summary_counts = Enum.frequencies_by(summaries, &resource_summary_scope_key/1)
    summary_count = length(summaries)

    summaries
    |> Enum.reduce({[], [], %{}}, fn summary, {invalid, valid, duplicate_indexes} ->
      key = resource_summary_scope_key(summary)
      count = Map.fetch!(summary_counts, key)

      cond do
        count > 1 ->
          index = Map.get(duplicate_indexes, key, 0) + 1
          duplicate = duplicate_resource_summary_input(summary, key, index, count)

          {[duplicate | invalid], valid, Map.put(duplicate_indexes, key, index)}

        mixed_wildcard_resource_summary_scope?(key, summary_count) ->
          invalid_summary = mixed_wildcard_resource_summary_input(summary)

          {[invalid_summary | invalid], valid, duplicate_indexes}

        true ->
          {invalid, [summary | valid], duplicate_indexes}
      end
    end)
    |> then(fn {invalid, valid, _duplicate_indexes} ->
      {Enum.reverse(invalid), Enum.reverse(valid)}
    end)
  end

  defp resource_summary_scope_key(%{"spacecraft_id" => spacecraft_id})
       when spacecraft_id not in [nil, ""],
       do: spacecraft_id

  defp resource_summary_scope_key(_summary), do: "*"

  defp duplicate_resource_summary_input(summary, key, index, count) do
    resource_summary_id = duplicate_resource_summary_id(key, index)

    %{
      "id" => "resource_projection:invalid_resource_summary:#{resource_summary_id}",
      "resource_summary_id" => resource_summary_id,
      "spacecraft_id" => Encoding.stable_id_or_nil(summary["spacecraft_id"]),
      "required_operator_action" => "review_invalid_resource_projection_summary",
      "approval_status" => "operator_review_required",
      "review_status" => "operator_review_required",
      "invalid_resource_summary_input" => true,
      "invalid_resource_summary_input_reason" => "duplicate_resource_summary_scope",
      "duplicate_resource_summary_scope" => true,
      "resource_summary_key" => duplicate_resource_summary_key(key),
      "duplicate_resource_summary_index" => index,
      "duplicate_resource_summary_count" => count,
      "source_resource_summary" => summary
    }
    |> Encoding.compact_map()
  end

  defp duplicate_resource_summary_id("*", index), do: "all_spacecraft:duplicate:#{index}"
  defp duplicate_resource_summary_id(key, index), do: "#{key}:duplicate:#{index}"

  defp duplicate_resource_summary_key("*"), do: "all_spacecraft"
  defp duplicate_resource_summary_key(key), do: key

  defp mixed_wildcard_resource_summary_scope?("*", summary_count), do: summary_count > 1
  defp mixed_wildcard_resource_summary_scope?(_key, _summary_count), do: false

  defp mixed_wildcard_resource_summary_input(summary) do
    resource_summary_id = "all_spacecraft:mixed_scope"

    %{
      "id" => "resource_projection:invalid_resource_summary:#{resource_summary_id}",
      "resource_summary_id" => resource_summary_id,
      "required_operator_action" => "review_invalid_resource_projection_summary",
      "approval_status" => "operator_review_required",
      "review_status" => "operator_review_required",
      "invalid_resource_summary_input" => true,
      "invalid_resource_summary_input_reason" => "mixed_wildcard_resource_summary_scope",
      "mixed_wildcard_resource_summary_scope" => true,
      "resource_summary_key" => "all_spacecraft",
      "source_resource_summary" => summary
    }
    |> Encoding.compact_map()
  end

  defp normalize_summary_battery_fields(summary) do
    battery_capacity_wh = Map.get(summary, "battery_capacity_wh")
    battery_energy_used_wh = Map.get(summary, "battery_energy_used_wh")
    battery_state_of_charge = Map.get(summary, "battery_state_of_charge")

    derived_state_of_charge =
      cond do
        is_number(battery_state_of_charge) ->
          battery_state_of_charge * 1.0

        is_number(battery_capacity_wh) and battery_capacity_wh > 0 and
            is_number(battery_energy_used_wh) ->
          ((battery_capacity_wh - battery_energy_used_wh) / battery_capacity_wh)
          |> max(0.0)
          |> min(1.0)

        true ->
          nil
      end

    summary
    |> Encoding.maybe_put("battery_state_of_charge", derived_state_of_charge)
    |> Encoding.maybe_put(
      "power_margin",
      Map.get(summary, "power_margin") || derived_state_of_charge
    )
  end

  defp normalize_resource_summary_numbers(summary) do
    summary
    |> normalize_number_fields(~w(
      battery_capacity_wh
      battery_energy_used_wh
      battery_energy_generated_wh
      storage_capacity_mb
      storage_used_mb
      downlink_capacity_mb
      fuel_margin
      power_margin
      battery_state_of_charge
      storage_margin
      downlink_margin
    ))
  end

  defp normalize_resource_availability_aliases(summary) do
    summary
    |> copy_resource_availability_aliases(@availability_value_aliases)
    |> copy_resource_availability_status_aliases(@availability_status_aliases)
    |> copy_resource_availability_aliases(%{"degraded" => @resource_degraded_aliases})
    |> normalize_resource_availability_boolean_values()
  end

  defp normalize_resource_margin_aliases(summary) do
    Enum.reduce(@all_margin_aliases, summary, fn {canonical_key, aliases}, acc ->
      Enum.reduce(aliases, acc, fn alias_key, acc ->
        copy_resource_margin_alias(acc, canonical_key, alias_key)
      end)
    end)
  end

  defp copy_resource_margin_alias(summary, canonical_key, alias_key) do
    case {Map.get(summary, canonical_key), Map.get(summary, alias_key)} do
      {nil, value} when value not in [nil, ""] -> Map.put(summary, canonical_key, value)
      _values -> summary
    end
  end

  defp normalize_resource_activity_type_lists(summary) do
    summary
    |> normalize_resource_activity_type_list("suppressed_activity_types")
    |> normalize_resource_activity_type_list("incompatible_activity_types")
  end

  defp normalize_resource_activity_token(value) do
    case canonical_token(value) do
      token when token in ["", "nil"] -> nil
      token -> alias_activity_token(token)
    end
  end

  defp normalize_resource_activity_type_list(summary, field) do
    case resource_activity_type_list(Map.get(summary, field)) do
      [] -> Map.delete(summary, field)
      values -> Map.put(summary, field, values)
    end
  end

  defp resource_activity_type_list(values) when is_list(values) do
    values
    |> Enum.flat_map(&resource_activity_type_list/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp resource_activity_type_list(%{} = value) do
    ["type", "activity_type", "direction"]
    |> Enum.flat_map(&resource_activity_type_list(Map.get(value, &1)))
  end

  defp resource_activity_type_list(value) when is_binary(value) do
    value
    |> String.split(",", trim: true)
    |> Enum.map(&normalize_resource_activity_token/1)
    |> Enum.reject(&is_nil/1)
  end

  defp resource_activity_type_list(nil), do: []

  defp resource_activity_type_list(value) when is_atom(value),
    do: value |> Atom.to_string() |> resource_activity_type_list()

  defp resource_activity_type_list(_value), do: []

  defp normalize_resource_availability_boolean_values(summary) do
    Enum.reduce(
      ["payload_available", "antenna_available", "spacecraft_available", "degraded"],
      summary,
      fn field, acc ->
        case resource_availability_boolean_value(Map.get(acc, field)) do
          value when is_boolean(value) -> Map.put(acc, field, value)
          nil -> acc
        end
      end
    )
  end

  defp copy_resource_availability_alias(summary, canonical_key, alias_key) do
    summary =
      if Map.has_key?(summary, canonical_key) or not Map.has_key?(summary, alias_key) do
        summary
      else
        Map.put(summary, canonical_key, Map.get(summary, alias_key))
      end

    Map.delete(summary, alias_key)
  end

  defp copy_resource_availability_aliases(summary, aliases_by_field) do
    Enum.reduce(aliases_by_field, summary, fn {canonical_key, aliases}, acc ->
      Enum.reduce(aliases, acc, fn alias_key, acc ->
        copy_resource_availability_alias(acc, canonical_key, alias_key)
      end)
    end)
  end

  defp copy_resource_availability_status_alias(summary, canonical_key, alias_key) do
    alias_value = resource_availability_boolean_value(Map.get(summary, alias_key))

    if Map.has_key?(summary, canonical_key) or not is_boolean(alias_value) do
      summary
    else
      Map.put(summary, canonical_key, alias_value)
    end
  end

  defp copy_resource_availability_status_aliases(summary, aliases_by_field) do
    Enum.reduce(aliases_by_field, summary, fn {canonical_key, aliases}, acc ->
      Enum.reduce(aliases, acc, fn alias_key, acc ->
        copy_resource_availability_status_alias(acc, canonical_key, alias_key)
      end)
    end)
  end

  defp resource_availability_boolean_value(value) when is_boolean(value), do: value

  defp resource_availability_boolean_value(value) when is_number(value) do
    cond do
      value == 1 -> true
      value == 0 -> false
      true -> nil
    end
  end

  defp resource_availability_boolean_value(value) when is_binary(value),
    do: availability_token(value)

  defp resource_availability_boolean_value(_value), do: nil

  defp normalize_number_fields(map, fields) do
    Enum.reduce(fields, map, fn field, acc ->
      if Map.has_key?(acc, field) do
        case Encoding.numeric_or_nil(Map.get(acc, field)) do
          value when is_number(value) -> Map.put(acc, field, value)
          _value -> acc
        end
      else
        acc
      end
    end)
  end
end
