defmodule OrbitalDynamics.CampaignPlanner.OperationalFeedbackSourceMetadata do
  @moduledoc false

  alias Orbital.Artifact.Encoding
  alias OrbitalDynamics.CampaignEvidence.Feedback.{Normalization, TrustBoundaries, Validation}
  alias OrbitalDynamics.CampaignPlanner.OperationalFeedbackInputValidation

  def source(source, feedback), do: source(source, feedback, %{})

  def source(_source, nil, _extra), do: nil

  def source(source, feedback, extra) when not is_map(feedback) do
    extra
    |> Map.merge(%{
      "source" => source,
      "input_keys" => ["invalid_operational_feedback_input"],
      "invalid_operational_feedback_input" => true,
      "invalid_operational_feedback_input_reason" =>
        "strategy_operational_feedback_must_be_object",
      "source_operational_feedback" => %{
        "invalid_feedback_shape" => Encoding.stringify_keys(feedback)
      }
    })
    |> Encoding.compact_map()
  end

  def source(source, feedback, extra) do
    feedback = Encoding.stringify_keys(feedback)
    input_keys = data_keys(feedback)

    invalid_feedback_sections =
      (invalid_sections(feedback) ++
         Map.get(extra, "invalid_operational_feedback_sections", []))
      |> Enum.uniq()

    if input_keys == [] and invalid_feedback_sections == [] do
      nil
    else
      feedback
      |> TrustBoundaries.source_summary()
      |> Map.merge(extra)
      |> Map.merge(%{
        "source" => source,
        "input_keys" => input_keys
      })
      |> maybe_put_invalid_sections(invalid_feedback_sections)
      |> Encoding.compact_map()
    end
  end

  def replay_source(source, feedback, extra, rows) do
    invalid_sections = OperationalFeedbackInputValidation.replay_sections(rows)

    source(source, feedback, extra)
    |> case do
      nil when invalid_sections == [] ->
        nil

      nil ->
        extra
        |> Map.merge(%{"source" => source, "input_keys" => []})
        |> put_invalid_sections(invalid_sections)
        |> Encoding.compact_map()

      source_map when invalid_sections == [] ->
        source_map

      source_map ->
        source_map
        |> put_invalid_sections(invalid_sections)
        |> Encoding.compact_map()
    end
  end

  def resolution(sources, input_keys) do
    input_key_set = MapSet.new(input_keys)

    Enum.reduce(sources, {%{}, %{}}, fn source, {effective_sources, overridden_sources} ->
      source_name = source["source"]

      source
      |> Map.get("input_keys", [])
      |> Enum.reduce({effective_sources, overridden_sources}, fn key,
                                                                 {effective_sources,
                                                                  overridden_sources} ->
        cond do
          not is_binary(source_name) or not MapSet.member?(input_key_set, key) ->
            {effective_sources, overridden_sources}

          previous_source = effective_sources[key] ->
            {
              Map.put(effective_sources, key, source_name),
              Map.update(overridden_sources, key, [previous_source], fn sources ->
                Enum.uniq(sources ++ [previous_source])
              end)
            }

          true ->
            {Map.put(effective_sources, key, source_name), overridden_sources}
        end
      end)
    end)
  end

  def field_from_source("operational_feedback." <> field), do: field
  def field_from_source(field), do: field

  def override?(nil), do: false
  def override?(feedback) when not is_map(feedback), do: true
  def override?(feedback), do: data_keys(feedback) != [] or invalid_sections(feedback) != []

  def put_invalid_sections(source, invalid_sections) do
    OperationalFeedbackInputValidation.put_sections(source, invalid_sections)
  end

  def invalid_sections(feedback) when is_map(feedback),
    do: Validation.feedback_sections(feedback, :planner)

  def invalid_sections(_feedback), do: []

  def data_keys(feedback) do
    feedback
    |> Normalization.normalize()
    |> Enum.filter(fn {_key, value} -> value_present?(value) end)
    |> Enum.map(fn {key, _value} -> key end)
    |> Enum.sort()
  end

  def value_present?(%{} = value), do: map_size(value) > 0
  def value_present?(_value), do: false

  defp maybe_put_invalid_sections(source, []), do: source

  defp maybe_put_invalid_sections(source, invalid_sections) do
    put_invalid_sections(source, invalid_sections)
  end
end
