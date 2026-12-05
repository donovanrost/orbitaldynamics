defmodule OrbitalDynamics.CampaignEvidence.Feedback.Validation do
  @moduledoc """
  Reports the operational-feedback input that `Feedback.Normalization` drops.

  `feedback_sections/2` checks the declared sections of a feedback map; `realized_sections/2`
  checks realized-activity rows (identity fields, unit-interval fields, weights). Both return
  lists of plain `%{"field" => ..., "reason" => ...}` section maps.

  The campaign planner and candidate refresh word two of the reasons differently, so the
  functions take a profile, `:planner` or `:refresh`, that selects the wording:

  | | `:planner` | `:refresh` |
  |---|---|---|
  | number outside 0..1 | `value_must_be_between_0_and_1` (`invalid_feedback_value`) | `entry_must_be_unit_interval_number` (`invalid_feedback_shape`) |
  | non-number in a unit-interval section | `entry_must_be_unit_interval_number` | `entry_must_be_number` |
  | entries with an invalid key | still checked | skipped |
  """

  alias Orbital.Artifact.Encoding
  alias OrbitalDynamics.CampaignEvidence.Feedback.Normalization

  @weight_fields ~w(feedback_weight feedback_sample_weight sample_weight confidence_weight)

  @quality_names ~w(image_quality_score product_quality_score quality_score cloud_cover_fraction
                    cloud_fraction cloud_cover blur_score image_blur_score sharpness_loss_fraction)

  @unit_interval_paths [["completed_fraction"]] ++
                         Enum.map(@quality_names, &[&1]) ++
                         Enum.map(
                           ~w(image_quality_score product_quality_score score cloud_cover_fraction
                              cloud_fraction cloud_cover blur_score image_blur_score
                              sharpness_loss_fraction),
                           &["quality", &1]
                         ) ++
                         Enum.map(
                           ~w(image_quality_score product_quality_score quality_score
                              cloud_cover_fraction cloud_fraction cloud_cover blur_score
                              image_blur_score sharpness_loss_fraction),
                           &["metadata", &1]
                         )

  @identity_paths [
    ["id"],
    ["realized_activity_id"],
    ["planned_activity_id"],
    ["activity_id"],
    ["timeline_id"],
    ["metadata", "timeline_id"],
    ["scenario_id"],
    ["metadata", "scenario_id"],
    ["ground_station_id"],
    ["station_id"],
    ["metadata", "ground_station_id"],
    ["metadata", "station_id"],
    ["target_id"],
    ["metadata", "target_id"],
    ["spacecraft_id"],
    ["satellite_id"],
    ["metadata", "spacecraft_id"],
    ["resource_id"],
    ["source_window_id"],
    ["metadata", "source_window_id"]
  ]
  @nested_identity [
    {"target", ["target_id", "id"]},
    {"station", ["station_id", "id"]},
    {"ground_station", ["ground_station_id", "station_id", "id"]},
    {"spacecraft", ["spacecraft_id", "id"]},
    {"satellite", ["satellite_id", "id"]},
    {"source_window", ["source_window_id", "id"]}
  ]

  @doc "The realized-activity paths read as unit-interval numbers, e.g. `[\"quality\", \"score\"]`."
  def realized_unit_interval_paths, do: @unit_interval_paths

  @doc "The realized-activity paths read as non-negative numbers (weights)."
  def realized_nonnegative_paths, do: Enum.map(@weight_fields, &[&1])

  @doc "Classifies a value as `{:ok, float}`, `:missing`, `{:invalid_number, n}` or `{:invalid_shape, v}`."
  def unit_interval_status(value),
    do: number_status(value, &(&1 >= 0.0 and &1 <= 1.0))

  @doc "Like `unit_interval_status/1` for non-negative numbers."
  def nonnegative_status(value), do: number_status(value, &(&1 >= 0.0))

  defp number_status(value, in_range?) do
    case Encoding.numeric_or_nil(value) do
      number when is_number(number) ->
        if in_range?.(number),
          do: {:ok, number},
          else: {:invalid_number, Encoding.numeric_value(value)}

      _value ->
        if missing?(value), do: :missing, else: {:invalid_shape, value}
    end
  end

  @doc "`nil` and the empty string count as an absent feedback value."
  def missing?(value), do: value in [nil, ""]

  # --- feedback sections --------------------------------------------------

  @doc "Invalid entries of the declared sections of one feedback map."
  def feedback_sections(feedback, profile) when is_map(feedback) do
    feedback
    |> declared_sections(profile)
    |> sort_sections(profile)
  end

  def feedback_sections(_feedback, _profile), do: []

  @doc """
  Everything wrong with the feedback a candidate-refresh request carries: the declared sections,
  a `realized_activities` field that is not a list, and the invalid realized-activity rows.
  """
  def refresh_sections(feedback) when is_map(feedback) do
    feedback = Encoding.stringify_keys(feedback)

    realized =
      case Map.fetch(feedback, "realized_activities") do
        :error -> []
        {:ok, rows} when is_list(rows) -> realized_sections(rows, :refresh)
        {:ok, other} -> [shape_section("realized_activities", other, "field_must_be_array")]
      end

    sort_sections(declared_sections(feedback, :refresh) ++ realized, :refresh)
  end

  def refresh_sections(_feedback), do: []

  defp declared_sections(feedback, profile) do
    feedback = Encoding.stringify_keys(feedback)

    (Normalization.sections() ++ [{"availability_overrides", :availability}])
    |> Enum.reject(fn {_field, kind} -> kind == :object end)
    |> Enum.flat_map(fn {field, kind} -> field_sections(feedback, field, kind, profile) end)
  end

  defp sort_sections(sections, :planner),
    do: Enum.sort_by(sections, &{&1["field"], Map.get(&1, "key", ""), &1["reason"]})

  defp sort_sections(sections, :refresh),
    do: Enum.sort_by(sections, &{&1["field"], Map.get(&1, "key", "")})

  defp field_sections(feedback, field, kind, profile) do
    case Map.fetch(feedback, field) do
      :error ->
        []

      {:ok, %{} = entries} ->
        key_sections(entries, field) ++ entry_sections(entries, field, kind, profile)

      {:ok, other} ->
        [shape_section(field, other, "field_must_be_object")]
    end
  end

  defp key_sections(entries, field) do
    for {key, _value} <- entries, not Normalization.key?(key) do
      %{"field" => field, "key" => key_label(key), "reason" => "key_must_be_stable_id"}
    end
  end

  defp entry_sections(entries, field, kind, profile) do
    for {key, value} <- entries,
        profile == :planner or Normalization.key?(key),
        reason <- entry_problems(kind, value, profile),
        do: entry_section(field, key, reason)
  end

  defp entry_problems(:factor, value, profile) do
    case Encoding.numeric_or_nil(value) do
      number when is_number(number) and number >= 0.0 and number <= 1.0 ->
        []

      number when is_number(number) ->
        [range_problem(number, profile)]

      _value ->
        [{shape_reason(profile), value}]
    end
  end

  defp entry_problems(:nonnegative, value, _profile) do
    case Encoding.numeric_or_nil(value) do
      number when is_number(number) and number >= 0.0 -> []
      number when is_number(number) -> [{"entry_must_be_nonnegative_number", number}]
      _value -> [{"entry_must_be_number", value}]
    end
  end

  defp entry_problems(:string, value, _profile) do
    if Normalization.valid_source_string?(value), do: [], else: [{"entry_must_be_string", value}]
  end

  defp entry_problems(:string_list, values, _profile) do
    if is_list(values) and Enum.all?(values, &Normalization.valid_source_string?/1),
      do: [],
      else: [{"entry_must_be_string_array", values}]
  end

  defp entry_problems(kind, value, _profile)
       when kind in [:uncertainty, :margin, :availability] do
    if is_map(value), do: [], else: [{"entry_must_be_object", value}]
  end

  defp entry_problems(:object, _value, _profile), do: []

  defp range_problem(number, :planner), do: {"value_must_be_between_0_and_1", {:value, number}}
  defp range_problem(number, :refresh), do: {"entry_must_be_unit_interval_number", number}

  defp shape_reason(:planner), do: "entry_must_be_unit_interval_number"
  defp shape_reason(:refresh), do: "entry_must_be_number"

  defp entry_section(field, key, {reason, {:value, number}}),
    do: %{"field" => field, "key" => key, "reason" => reason, "invalid_feedback_value" => number}

  defp entry_section(field, key, {reason, shape}) do
    %{
      "field" => field,
      "key" => key,
      "reason" => reason,
      "invalid_feedback_shape" => Encoding.encode_value(shape)
    }
  end

  defp shape_section(field, value, reason) do
    %{
      "field" => field,
      "reason" => reason,
      "invalid_feedback_shape" => Encoding.encode_value(value)
    }
  end

  defp key_label(key) when is_binary(key), do: key
  defp key_label(key), do: inspect(key)

  # --- realized activities ------------------------------------------------

  @doc "Whether a realized activity has an identity field that is not a stable id."
  def invalid_realized_input?(%{} = activity),
    do: identity_sections(Encoding.stringify_keys(activity)) != []

  def invalid_realized_input?(_activity), do: true

  @doc "Invalid fields of every realized-activity row, tagged with the 1-based `row_index`."
  def realized_sections(rows, profile) do
    rows
    |> Enum.with_index(1)
    |> Enum.flat_map(fn {row, index} ->
      case Encoding.stringify_keys(row) do
        %{} = row ->
          (identity_sections(row) ++ unit_interval_sections(row, profile) ++ weight_sections(row))
          |> Enum.map(&Map.put(&1, "row_index", index))

        invalid ->
          [
            %{
              "field" => "realized_activities",
              "row_index" => index,
              "reason" => "entry_must_be_object",
              "invalid_feedback_shape" => Encoding.encode_value(invalid)
            }
          ]
      end
    end)
  end

  @doc "The row's own id, from `id`, `realized_activity_id` or `activity_id`."
  def row_id(row) do
    raw_identifier(row["id"]) || raw_identifier(row["realized_activity_id"]) ||
      raw_identifier(row["activity_id"])
  end

  defp identity_sections(row) do
    for {field, value} <- identity_values(row),
        identifier = raw_identifier(value),
        not Encoding.stable_id?(identifier) do
      Encoding.compact_map(%{
        "field" => "realized_activities.#{field}",
        "key" => identifier,
        "reason" => "key_must_be_stable_id",
        "row_id" => row_id(row)
      })
    end
  end

  defp identity_values(row) do
    Enum.map(@identity_paths, &{Enum.join(&1, "."), get_in_map_path(row, &1)}) ++
      for {object, keys} <- @nested_identity do
        {object <> ".id",
         case Map.get(row, object) do
           %{} = nested -> Enum.find_value(keys, &Map.get(nested, &1))
           _other -> nil
         end}
      end
  end

  defp get_in_map(%{} = map, key), do: Map.get(map, key)
  defp get_in_map(_other, _key), do: nil

  defp unit_interval_sections(row, profile) do
    for {field, value} <- path_values(row, @unit_interval_paths),
        problem <- unit_interval_row_problems(value, profile) do
      row_section(row, field, problem)
    end
  end

  defp weight_sections(row) do
    for {field, value} <- path_values(row, realized_nonnegative_paths()),
        problem <- nonnegative_row_problems(value) do
      row_section(row, field, problem)
    end
  end

  defp path_values(row, paths) do
    paths
    |> Enum.map(&{Enum.join(&1, "."), get_in_map_path(row, &1)})
    |> Enum.reject(fn {_field, value} -> missing?(value) end)
  end

  defp get_in_map_path(row, [key]), do: Map.get(row, key)
  defp get_in_map_path(row, [section, key]), do: get_in_map(Map.get(row, section), key)

  defp unit_interval_row_problems(value, profile) do
    case unit_interval_status(value) do
      {:ok, _number} -> []
      :missing -> []
      {:invalid_number, number} -> [row_range_problem(number, profile)]
      {:invalid_shape, shape} -> [{"entry_must_be_unit_interval_number", shape}]
    end
  end

  defp row_range_problem(number, :planner),
    do: {"value_must_be_between_0_and_1", {:value, number}}

  defp row_range_problem(number, :refresh), do: {"entry_must_be_unit_interval_number", number}

  defp nonnegative_row_problems(value) do
    case nonnegative_status(value) do
      {:ok, _number} -> []
      :missing -> []
      {:invalid_number, number} -> [{"entry_must_be_nonnegative_number", number}]
      {:invalid_shape, shape} -> [{"entry_must_be_nonnegative_number", shape}]
    end
  end

  defp row_section(row, field, {reason, {:value, number}}) do
    Encoding.compact_map(%{
      "field" => "realized_activities.#{field}",
      "reason" => reason,
      "invalid_feedback_value" => number,
      "row_id" => row_id(row)
    })
  end

  defp row_section(row, field, {reason, shape}) do
    Encoding.compact_map(%{
      "field" => "realized_activities.#{field}",
      "reason" => reason,
      "invalid_feedback_shape" => Encoding.encode_value(shape),
      "row_id" => row_id(row)
    })
  end

  defp raw_identifier(value) when is_binary(value) and value != "", do: value
  defp raw_identifier(value) when is_atom(value) and not is_nil(value), do: Atom.to_string(value)
  defp raw_identifier(value) when is_integer(value), do: Integer.to_string(value)
  defp raw_identifier(_value), do: nil
end
