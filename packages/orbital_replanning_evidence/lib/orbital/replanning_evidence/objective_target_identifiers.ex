defmodule Orbital.ReplanningEvidence.ObjectiveTargetIdentifiers do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias Orbital.CampaignEvidence.ObjectivePressure.Contexts, as: ObjectivePressureContexts
  alias Orbital.CampaignEvidence.ScalarValues

  def target_id_values(row, fields) do
    fields
    |> Enum.flat_map(fn field -> target_ids(Map.get(row, field)) end)
    |> Enum.filter(&ScalarValues.stable_id_string?(&1))
    |> Enum.uniq()
  end

  def target_ids(values) when is_list(values) do
    Enum.flat_map(values, &target_ids(&1))
  end

  def target_ids(%{} = target) do
    target = Encoding.stringify_keys(target)
    [Map.get(target, "target_id") || Map.get(target, "id")]
  end

  def target_ids(value) do
    [Encoding.encode_value(value)]
  end

  def target_count_or_nil(target_ids) do
    target_ids
    |> Enum.uniq()
    |> case do
      [] -> nil
      ids -> length(ids)
    end
  end

  def target_spec(row, target_id) do
    target_spec(row, target_id, default_target_spec_fields(row))
  end

  def target_spec_from_fields(row, target_id, fields) do
    target_spec(row, target_id, fields)
  end

  def target_spec(row, target_id, fields) do
    fields
    |> target_specs()
    |> Enum.find(fn target ->
      (Map.get(target, "target_id") || Map.get(target, "id")) == target_id
    end)
    |> case do
      %{} = target -> target
      _target -> gap_context_target_spec(row, target_id) || %{}
    end
  end

  defp gap_context_target_spec(row, target_id) do
    ObjectivePressureContexts.gap_context_target_spec(
      row,
      target_id
    )
  end

  defp default_target_spec_fields(row) do
    [
      row["target"],
      row["targets"],
      row["target_spec"],
      row["target_specs"],
      row["required_target"],
      row["required_targets"],
      row["committed_target"],
      row["committed_targets"],
      row["priority_target"],
      row["priority_targets"],
      row["candidate_target"],
      row["candidate_targets"],
      row["uncovered_target"],
      row["uncovered_targets"],
      row["unsatisfied_target"],
      row["unsatisfied_targets"],
      row["missing_target"],
      row["missing_targets"],
      row["missed_target"],
      row["missed_targets"],
      row["missed_observation_target"],
      row["missed_observation_targets"],
      row["revisit_target"],
      row["revisit_targets"],
      row["required_revisit_target"],
      row["required_revisit_targets"],
      row["missing_revisit_target"],
      row["missing_revisit_targets"],
      row["coverage_target"],
      row["coverage_targets"],
      row["required_coverage_target"],
      row["required_coverage_targets"],
      row["missing_coverage_target"],
      row["missing_coverage_targets"],
      row["target_gap_target"],
      row["target_gap_targets"]
    ]
  end

  defp target_specs(values) do
    values
    |> List.flatten()
    |> Enum.map(fn
      %{} = target -> Encoding.stringify_keys(target)
      _target -> nil
    end)
    |> Enum.reject(&is_nil/1)
  end
end
