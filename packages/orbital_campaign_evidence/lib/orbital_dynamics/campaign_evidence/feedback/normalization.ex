defmodule OrbitalDynamics.CampaignEvidence.Feedback.Normalization do
  @moduledoc """
  The one normalization of operational feedback.

  Operational feedback is a map of named sections (`contact_success_rate`, `downlink_demand_mb`,
  `resource_availability_overrides`, ...). Every section maps an identifier to one entry. The
  entry kind of each section is declared in `sections/0`; `normalize/1` keeps the entries that
  are valid for their kind and drops the others. Both the campaign planner and candidate refresh
  normalize feedback through this module, and `Feedback.Validation` reports the entries that
  `normalize/1` would drop.

  Resource availability tokens (`"nominal"`, `"offline"`, ...) and the alias fields of margin and
  availability entries (`"payload_status"`, `"battery_soc"`, ...) are declared as data below.
  """

  alias Orbital.Artifact.Encoding

  @sections [
    {"contact_success_rate", :factor},
    {"observation_success_rate", :factor},
    {"image_quality_score", :factor},
    {"image_quality_status", :string},
    {"image_quality_source", :string},
    {"cloud_cover_fraction", :factor},
    {"blur_score", :factor},
    {"maneuver_success_rate", :factor},
    {"maneuver_execution_uncertainty", :uncertainty},
    {"command_success_rate", :factor},
    {"station_throughput_factor", :factor},
    {"downlink_demand_mb", :nonnegative},
    {"downlink_demand_sources", :string_list},
    {"downlink_demand_context", :object},
    {"target_priority_overrides", :nonnegative},
    {"resource_margin_overrides", :margin},
    {"resource_availability_overrides", :availability}
  ]

  @true_tokens ~w(true 1 yes y available nominal operational enabled)
  @false_tokens ~w(false 0 no n unavailable offline down outage maintenance disabled)

  # {canonical, alias}: the alias is copied to the canonical key unless that is present, then removed.
  @margin_aliases [
    {"storage_margin", "storage_capacity_margin"},
    {"downlink_margin", "downlink_capacity_margin"},
    {"battery_state_of_charge", "battery_soc"},
    {"min_operating_temperature_c", "minimum_operating_temperature_c"},
    {"max_operating_temperature_c", "maximum_operating_temperature_c"},
    {"min_operating_temperature_c", "min_temperature_c"},
    {"max_operating_temperature_c", "max_temperature_c"}
  ]

  @margin_numbers ~w(fuel_margin power_margin storage_margin downlink_margin thermal_margin_c
                     temperature_c actual_temperature_c measured_temperature_c
                     planned_temperature_c min_operating_temperature_c
                     max_operating_temperature_c thermal_confidence battery_capacity_wh
                     battery_energy_used_wh battery_state_of_charge)

  @temperature_fields ~w(actual_temperature_c measured_temperature_c temperature_c
                         planned_temperature_c)

  @availability_value_aliases [
    {"payload_available", "payload_available?"},
    {"antenna_available", "antenna_available?"},
    {"spacecraft_available", "spacecraft_available?"},
    {"degraded", "degraded?"}
  ]
  # Aliases whose value must read as a boolean to be copied; the alias is removed afterwards.
  @availability_boolean_aliases [{"spacecraft_available", "spacecraft_availability"}]
  # Status aliases: copied when they read as a boolean; the alias key is kept.
  @availability_status_aliases [
    {"payload_available", "payload_status"},
    {"antenna_available", "antenna_status"},
    {"spacecraft_available", "spacecraft_status"}
  ]
  @availability_boolean_fields ~w(payload_available antenna_available spacecraft_available degraded)

  @doc "The declared sections, `{field, entry_kind}`, in report order."
  def sections, do: @sections

  @doc "Whether `key` can identify a feedback entry."
  def key?(key), do: Encoding.stable_id?(key)

  @doc "Whether `value` is a non-empty string or a non-nil atom (a feedback source label)."
  def valid_source_string?(value) when is_binary(value), do: value != ""
  def valid_source_string?(value) when is_atom(value), do: not is_nil(value)
  def valid_source_string?(_value), do: false

  @doc """
  Normalizes feedback into every declared section (missing sections become `%{}`).

  Accepts a map with string or atom keys, a struct, or anything else (treated as empty).
  """
  def normalize(feedback) when is_map(feedback) do
    feedback = Encoding.stringify_keys(feedback)

    Map.new(@sections, fn {field, kind} ->
      {field, normalize_section(kind, section_input(feedback, field))}
    end)
  end

  def normalize(_feedback), do: normalize(%{})

  @doc """
  Normalizes explicit feedback: only the sections that hold entries, plus the declared
  `trust_boundary` and `provenance` when present.
  """
  def normalize_explicit(feedback) when is_map(feedback) do
    feedback = Encoding.stringify_keys(feedback)

    feedback
    |> normalize()
    |> Map.put("trust_boundary", Map.get(feedback, "trust_boundary"))
    |> Map.put("provenance", Map.get(feedback, "provenance"))
    |> Map.reject(fn {_key, value} -> value in [nil, %{}, []] end)
  end

  @doc "Normalizes both sides and merges them section by section; `explicit` wins."
  def merge(derived, explicit) do
    explicit = normalize(explicit)

    Map.new(normalize(derived), fn {section, values} ->
      {section, Map.merge(values, Map.fetch!(explicit, section))}
    end)
  end

  # --- availability -------------------------------------------------------

  @doc "Reads a boolean from a boolean, 0/1 or a declared availability token; `nil` otherwise."
  def resource_availability_boolean_value(value) when is_boolean(value), do: value
  def resource_availability_boolean_value(value) when is_number(value) and value == 1, do: true
  def resource_availability_boolean_value(value) when is_number(value) and value == 0, do: false

  def resource_availability_boolean_value(value) when is_binary(value) do
    case value |> String.trim() |> String.downcase() do
      token when token in @true_tokens -> true
      token when token in @false_tokens -> false
      _token -> nil
    end
  end

  def resource_availability_boolean_value(_value), do: nil

  @doc "Resolves availability aliases of one entry and reads its availability tokens as booleans."
  def normalize_resource_availability_aliases(%{} = value) do
    value = Encoding.stringify_keys(value)

    value =
      Enum.reduce(@availability_value_aliases, value, fn {canonical, alias_key}, acc ->
        move_alias(acc, canonical, alias_key)
      end)

    value =
      Enum.reduce(@availability_boolean_aliases, value, fn {canonical, alias_key}, acc ->
        alias_value = resource_availability_boolean_value(Map.get(acc, alias_key))

        if Map.has_key?(acc, canonical) or not is_boolean(alias_value),
          do: acc,
          else: acc |> Map.put(canonical, alias_value) |> Map.delete(alias_key)
      end)

    value =
      Enum.reduce(@availability_status_aliases, value, fn {canonical, alias_key}, acc ->
        copy_resource_availability_status_alias(acc, canonical, alias_key)
      end)

    Enum.reduce(@availability_boolean_fields, value, fn field, acc ->
      case resource_availability_boolean_value(Map.get(acc, field)) do
        bool when is_boolean(bool) -> Map.put(acc, field, bool)
        nil -> acc
      end
    end)
  end

  def normalize_resource_availability_aliases(value), do: value

  @doc "Copies a boolean-reading alias to the canonical key unless that is present (keeps the alias)."
  def copy_resource_availability_status_alias(value, canonical_key, alias_key) do
    alias_value = resource_availability_boolean_value(Map.get(value, alias_key))

    if Map.has_key?(value, canonical_key) or not is_boolean(alias_value),
      do: value,
      else: Map.put(value, canonical_key, alias_value)
  end

  # --- margins ------------------------------------------------------------

  @doc "Resolves margin aliases of one entry and derives power and thermal margins."
  def normalize_resource_margin_aliases(%{} = value) do
    value = Encoding.stringify_keys(value)

    @margin_aliases
    |> Enum.reduce(value, fn {canonical, alias_key}, acc ->
      move_alias(acc, canonical, alias_key)
    end)
    |> put_power_margin()
    |> put_thermal_margin()
    |> normalize_margin_numbers()
  end

  def normalize_resource_margin_aliases(value), do: value

  defp put_power_margin(value) do
    case {Map.get(value, "power_margin"),
          Encoding.numeric_or_nil(Map.get(value, "battery_state_of_charge"))} do
      {nil, charge} when is_number(charge) -> Map.put(value, "power_margin", charge)
      _other -> value
    end
  end

  defp put_thermal_margin(value) do
    with nil <- Encoding.numeric_or_nil(Map.get(value, "thermal_margin_c")),
         temperature when is_number(temperature) <-
           Encoding.first_number_in(value, @temperature_fields),
         margin when is_number(margin) <- thermal_bound_margin(value, temperature) do
      value |> Map.put("thermal_margin_c", margin) |> Map.put_new("temperature_c", temperature)
    else
      _other -> value
    end
  end

  defp thermal_bound_margin(value, temperature) do
    min_c = Encoding.numeric_or_nil(Map.get(value, "min_operating_temperature_c"))
    max_c = Encoding.numeric_or_nil(Map.get(value, "max_operating_temperature_c"))

    case {min_c, max_c} do
      {min_c, max_c} when is_number(min_c) and is_number(max_c) ->
        min(temperature - min_c, max_c - temperature)

      {min_c, nil} when is_number(min_c) ->
        temperature - min_c

      {nil, max_c} when is_number(max_c) ->
        max_c - temperature

      _bounds ->
        nil
    end
  end

  defp normalize_margin_numbers(value) do
    Enum.reduce(@margin_numbers, value, fn field, acc ->
      with true <- Map.has_key?(acc, field),
           number when is_number(number) <- Encoding.numeric_or_nil(Map.get(acc, field)) do
        Map.put(acc, field, number)
      else
        false -> acc
        _invalid -> Map.delete(acc, field)
      end
    end)
  end

  # --- sections -----------------------------------------------------------

  defp section_input(feedback, "resource_availability_overrides") do
    Map.merge(
      map_or_empty(Map.get(feedback, "availability_overrides")),
      map_or_empty(Map.get(feedback, "resource_availability_overrides"))
    )
  end

  defp section_input(feedback, field), do: Map.get(feedback, field, %{})

  defp map_or_empty(%{} = map), do: map
  defp map_or_empty(_value), do: %{}

  defp normalize_section(kind, %{} = values) do
    Enum.reduce(values, %{}, fn {key, value}, acc ->
      with true <- key?(key), {:ok, entry} <- entry(kind, value) do
        Map.put(acc, Encoding.key_string(key), entry)
      else
        _skip -> acc
      end
    end)
  end

  defp normalize_section(_kind, _values), do: %{}

  defp entry(:factor, value) do
    case Encoding.numeric_or_nil(value) do
      number when is_number(number) and number >= 0.0 and number <= 1.0 -> {:ok, number}
      _other -> :skip
    end
  end

  defp entry(:nonnegative, value) do
    case Encoding.numeric_or_nil(value) do
      number when is_number(number) and number >= 0.0 -> {:ok, number}
      _other -> :skip
    end
  end

  defp entry(:string, value) do
    case source_string(value) do
      string when is_binary(string) -> {:ok, string}
      nil -> :skip
    end
  end

  defp entry(:string_list, values) when is_list(values) do
    if Enum.all?(values, &valid_source_string?/1) do
      case values |> Enum.map(&source_string/1) |> Enum.reject(&is_nil/1) |> Enum.uniq() do
        [] -> :skip
        sources -> {:ok, Enum.sort(sources)}
      end
    else
      :skip
    end
  end

  defp entry(:object, %{} = value), do: {:ok, Encoding.compact_map(value)}

  defp entry(:uncertainty, %{} = value) do
    {:ok,
     Encoding.compact_map(%{
       "execution_uncertainty_status" => Map.get(value, "execution_uncertainty_status"),
       "execution_uncertainty" => map_or_nil(Map.get(value, "execution_uncertainty")),
       "timing_3sigma_s" => Encoding.numeric_or_nil(Map.get(value, "timing_3sigma_s")),
       "delta_v_3sigma_km_s" => triplet_or_nil(Map.get(value, "delta_v_3sigma_km_s")),
       "delta_v_3sigma_magnitude_km_s" =>
         Encoding.numeric_or_nil(Map.get(value, "delta_v_3sigma_magnitude_km_s")),
       "execution_uncertainty_source" => Map.get(value, "execution_uncertainty_source")
     })}
  end

  defp entry(:margin, %{} = value), do: {:ok, normalize_resource_margin_aliases(value)}

  defp entry(:availability, %{} = value),
    do: {:ok, normalize_resource_availability_aliases(value)}

  defp entry(_kind, _value), do: :skip

  defp source_string(value) when is_binary(value) and value != "", do: value
  defp source_string(value) when is_atom(value) and not is_nil(value), do: Atom.to_string(value)
  defp source_string(_value), do: nil

  defp map_or_nil(%{} = value), do: value
  defp map_or_nil(_value), do: nil

  defp triplet_or_nil([_, _, _] = values) do
    triplet = Enum.map(values, &Encoding.numeric_or_nil/1)
    if Enum.all?(triplet, &is_number/1), do: triplet
  end

  defp triplet_or_nil(_values), do: nil

  defp move_alias(value, canonical, alias_key) do
    value =
      if Map.has_key?(value, canonical) or not Map.has_key?(value, alias_key),
        do: value,
        else: Map.put(value, canonical, Map.get(value, alias_key))

    Map.delete(value, alias_key)
  end
end
