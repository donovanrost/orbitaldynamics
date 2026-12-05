defmodule OrbitalDynamics.CampaignPlanner.ObjectivePressureContexts do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.ScalarValues
  alias OrbitalDynamics.CampaignPlanner.ScoreTermIdentifiers

  def observation_context_value(row, fields) do
    row
    |> observation_contexts()
    |> Enum.find_value(fn context ->
      Enum.find_value(fields, fn field -> Map.get(context, field) end)
    end)
  end

  def observation_context_entity_id(row, fields, entity_keys) do
    row
    |> observation_contexts()
    |> Enum.find_value(fn context ->
      Enum.find_value(fields, fn field ->
        context
        |> Map.get(field)
        |> ScoreTermIdentifiers.entity_id(entity_keys)
      end)
    end)
  end

  def observation_context_number(row, fields) do
    row
    |> observation_context_value(fields)
    |> ScalarValues.numeric_or_nil()
  end

  def observation_contexts(row) do
    [
      row["source_observation"],
      row["source_observations"],
      row["observation"],
      row["observations"],
      row["selected_observation"],
      row["selected_observations"],
      row["satisfied_observation"],
      row["satisfied_observations"],
      row["candidate_observation"],
      row["candidate_observations"],
      row["source_activity"],
      row["source_activities"],
      row["activity"],
      row["activities"]
    ]
    |> Enum.flat_map(&observation_context_maps(&1))
  end

  def observation_context_maps(values) when is_list(values) do
    Enum.flat_map(values, &observation_context_maps(&1))
  end

  def observation_context_maps(%{} = context) do
    [Encoding.stringify_keys(context)]
  end

  def observation_context_maps(_context), do: []

  def gap_context_target_ids(row) do
    row
    |> gap_contexts()
    |> Enum.flat_map(fn context ->
      [
        context["target_id"],
        context["&ScoreTermIdentifiers.target_ids/1"],
        context["target"],
        context["targets"],
        context["target_spec"],
        context["target_specs"]
      ]
      |> Enum.flat_map(&ScoreTermIdentifiers.target_ids(&1))
    end)
    |> Enum.filter(&ScalarValues.stable_id_string?(&1))
    |> Enum.uniq()
  end

  def gap_context_target_spec(row, target_id) do
    row
    |> gap_contexts()
    |> Enum.find_value(fn context ->
      cond do
        context["target_id"] == target_id ->
          context

        true ->
          context
          |> gap_context_target_specs()
          |> Enum.find(fn target ->
            (Map.get(target, "target_id") || Map.get(target, "id")) == target_id
          end)
      end
    end)
  end

  def gap_context_target_specs(context) do
    [
      context["target"],
      context["targets"],
      context["target_spec"],
      context["target_specs"]
    ]
    |> List.flatten()
    |> Enum.map(fn
      %{} = target -> Encoding.stringify_keys(target)
      _target -> nil
    end)
    |> Enum.reject(&is_nil/1)
  end

  def gap_contexts(row) do
    [
      row["source_observation"],
      row["source_observations"],
      row["observation"],
      row["observations"],
      row["candidate_observation"],
      row["candidate_observations"],
      row["source_activity"],
      row["source_activities"],
      row["activity"],
      row["activities"],
      row["candidate_activity"],
      row["candidate_activities"]
    ]
    |> Enum.flat_map(&observation_context_maps(&1))
  end
end
