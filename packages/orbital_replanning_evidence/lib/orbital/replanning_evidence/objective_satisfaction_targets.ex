defmodule Orbital.ReplanningEvidence.ObjectiveSatisfactionTargets do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias Orbital.CampaignEvidence.ObjectivePressure.Contexts, as: ObjectivePressureContexts
  alias Orbital.ReplanningEvidence.ObjectiveSatisfactionMetrics
  alias Orbital.ReplanningEvidence.ObjectiveTargetIdentifiers
  alias Orbital.CampaignEvidence.ScalarValues
  alias Orbital.ReplanningEvidence.ScoreTermValues
  alias Orbital.CampaignEvidence.Common.TargetObservationObjectiveType

  @selected_target_fields [
    "selected_targets",
    "satisfied_targets",
    "selected_revisit_targets",
    "satisfied_revisit_targets",
    "selected_coverage_targets",
    "satisfied_coverage_targets",
    "selected_target_ids",
    "satisfied_target_ids",
    "selected_revisit_target_ids",
    "satisfied_revisit_target_ids",
    "selected_coverage_target_ids",
    "satisfied_coverage_target_ids"
  ]

  @required_target_fields [
    "target_ids",
    "targets",
    "target_specs",
    "required_targets",
    "required_target",
    "committed_targets",
    "committed_target",
    "priority_targets",
    "priority_target",
    "candidate_targets",
    "candidate_target",
    "uncovered_targets",
    "uncovered_target",
    "unsatisfied_targets",
    "unsatisfied_target",
    "missing_targets",
    "missing_target",
    "missed_targets",
    "missed_target",
    "missed_observation_targets",
    "missed_observation_target",
    "revisit_targets",
    "revisit_target",
    "required_revisit_targets",
    "required_revisit_target",
    "missing_revisit_targets",
    "missing_revisit_target",
    "coverage_targets",
    "coverage_target",
    "required_coverage_targets",
    "required_coverage_target",
    "missing_coverage_targets",
    "missing_coverage_target",
    "target_gap_targets",
    "target_gap_target",
    "missed_target_ids",
    "missed_observation_target_ids",
    "candidate_target_ids",
    "required_target_ids",
    "uncovered_target_ids",
    "unsatisfied_target_ids",
    "missing_target_ids",
    "revisit_target_ids",
    "required_revisit_target_ids",
    "missing_revisit_target_ids",
    "coverage_target_ids",
    "required_coverage_target_ids",
    "missing_coverage_target_ids",
    "target_gap_ids"
  ]

  @requirement_universe_target_fields [
    "target_ids",
    "targets",
    "target_specs",
    "required_targets",
    "required_target",
    "committed_targets",
    "committed_target",
    "priority_targets",
    "priority_target",
    "candidate_targets",
    "candidate_target",
    "revisit_targets",
    "revisit_target",
    "required_revisit_targets",
    "required_revisit_target",
    "coverage_targets",
    "coverage_target",
    "required_coverage_targets",
    "required_coverage_target",
    "candidate_target_ids",
    "required_target_ids",
    "revisit_target_ids",
    "required_revisit_target_ids",
    "coverage_target_ids",
    "required_coverage_target_ids"
  ]

  def target_objective_type("coverage"), do: "target_coverage"

  def target_objective_type(objective),
    do: TargetObservationObjectiveType.canonical(objective) || objective

  def target_reasons(row) do
    []
    |> maybe_append_reason(true, "objective_satisfaction_target_gap")
    |> maybe_append_reason(
      score_term_target_gap?(row),
      "objective_satisfaction_score_term_target_gap"
    )
    |> maybe_append_reason(row["status"] not in [nil, ""], "objective_status_#{row["status"]}")
    |> Enum.reverse()
  end

  def target_priority(row, target_spec) do
    [
      target_spec["priority"],
      target_spec["target_priority"],
      row["priority"],
      row["target_priority"],
      row["objective_priority"]
    ]
    |> Enum.map(&ScalarValues.numeric_or_nil(&1))
    |> Enum.find(&is_number/1)
  end

  def target_number(row, target_spec, field) do
    ScalarValues.numeric_or_nil(Map.get(target_spec, field) || Map.get(row, field))
  end

  def required_target_observations(row) do
    explicit = required_observations(row)
    score_term_requirement = required_observations_from_score_terms(row)
    target_count_requirement = required_target_count(row)

    cond do
      is_number(explicit) ->
        max(ceil_count(explicit), 1)

      is_number(score_term_requirement) ->
        max(ceil_count(score_term_requirement), 1)

      is_number(target_count_requirement) ->
        max(ceil_count(target_count_requirement), 1)

      is_nil(row["target_id"]) and row["objective"] in ["target_coverage", "coverage"] ->
        1

      true ->
        row
        |> ObjectiveSatisfactionMetrics.required_contacts()
        |> case do
          value when is_number(value) -> max(ceil_count(value), 1)
          _value -> 1
        end
    end
  end

  def planned_target_observations(row, target_id) do
    explicit = planned_observations(row)
    selected_target_count = selected_target_count(row)
    universe_targets = requirement_universe_target_ids(row)

    selected_targets =
      row
      |> ObjectiveTargetIdentifiers.target_id_values(@selected_target_fields)
      |> MapSet.new()

    cond do
      is_number(explicit) and target_id in gap_target_ids(row) ->
        explicit

      is_number(explicit) and row["target_id"] == target_id ->
        explicit

      is_number(selected_target_count) and target_id in gap_target_ids(row) and
          universe_targets != [] ->
        selected_target_count

      MapSet.member?(selected_targets, target_id) ->
        1

      row["target_id"] == target_id ->
        row
        |> ObjectiveSatisfactionMetrics.planned_contacts()
        |> ceil_count()

      true ->
        0
    end
  end

  def required_observations(row) do
    explicit =
      [
        row["required_observations"],
        row["required_observation_count"],
        row["required_target_observations"],
        row["required_target_observation_count"],
        row["target_required_observation_count"],
        row["required_revisits"],
        row["required_revisit_count"],
        row["target_required_revisit_count"],
        row["required_coverage_count"],
        row["target_required_coverage_count"]
      ]
      |> Enum.map(&ScalarValues.numeric_or_nil(&1))
      |> Enum.find(&is_number/1)

    explicit || required_observations_from_direct_gap(row)
  end

  def planned_observations(row) do
    [
      row["planned_observations"],
      row["selected_observations"],
      row["selected_observation_count"],
      row["planned_observation_count"],
      row["satisfied_observations"],
      row["satisfied_observation_count"],
      row["target_planned_observation_count"],
      row["planned_revisits"],
      row["selected_revisits"],
      row["satisfied_revisits"],
      row["planned_revisit_count"],
      row["selected_revisit_count"],
      row["satisfied_revisit_count"],
      row["target_planned_revisit_count"],
      row["planned_coverage_count"],
      row["selected_coverage_count"],
      row["satisfied_coverage_count"],
      row["target_planned_coverage_count"]
    ]
    |> Enum.map(&ScalarValues.numeric_or_nil(&1))
    |> Enum.find(&is_number/1)
  end

  def required_target_count(row) do
    row
    |> ObjectiveTargetIdentifiers.target_id_values(@required_target_fields)
    |> ObjectiveTargetIdentifiers.target_count_or_nil()
  end

  def selected_target_count(row) do
    row
    |> ObjectiveTargetIdentifiers.target_id_values(@selected_target_fields)
    |> ObjectiveTargetIdentifiers.target_count_or_nil()
  end

  def requirement_universe_target_ids(row) do
    ObjectiveTargetIdentifiers.target_id_values(row, @requirement_universe_target_fields)
  end

  def candidate_windows(row) do
    case Map.get(row, "candidate_windows") || Map.get(row, "candidate_observation_windows") do
      windows when is_list(windows) and windows != [] -> windows
      _windows -> nil
    end
  end

  def allowed_scenario_ids(row) do
    [
      row["allowed_scenario_ids"],
      row["allowed_spacecraft_ids"],
      row["spacecraft_constraints"]
    ]
    |> List.flatten()
    |> Enum.map(&Encoding.encode_value(&1))
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> case do
      [] -> nil
      ids -> ids
    end
  end

  def coverage_objective_id(%{"objective" => objective} = row)
      when objective in ["target_coverage", "coverage"] do
    row["coverage_objective_id"] || row["objective_id"] || row["id"]
  end

  def coverage_objective_id(_row), do: nil

  def gap_target_ids(row) do
    selected_targets =
      row
      |> ObjectiveTargetIdentifiers.target_id_values(@selected_target_fields)
      |> MapSet.new()

    explicit_targets =
      ObjectiveTargetIdentifiers.target_id_values(
        row,
        ["target_id", "target", "target_spec"] ++ @required_target_fields
      ) ++
        ObjectivePressureContexts.gap_context_target_ids(row)

    explicit_targets
    |> Enum.reject(&MapSet.member?(selected_targets, &1))
    |> case do
      [] ->
        explicit_targets

      targets ->
        targets
    end
    |> Enum.uniq()
    |> Enum.sort()
  end

  def score_term_target_gap?(row),
    do: positive_number?(score_term_target_gap(row))

  def score_term_target_gap(row) do
    ScoreTermValues.number(row, [
      "observation_count_gap",
      "missing_observation_count",
      "target_observation_gap_count",
      "missed_target_count",
      "target_gap_count",
      "target_coverage_gap_count",
      "coverage_gap_count",
      "observation_shortfall_count",
      "revisit_gap_count",
      "missing_revisit_count",
      "target_revisit_gap_count",
      "revisit_shortfall_count",
      "coverage_shortfall_count"
    ])
  end

  def direct_target_gap(row) do
    [
      row["observation_count_gap"],
      row["missing_observation_count"],
      row["target_observation_gap_count"],
      row["observation_shortfall_count"],
      row["revisit_gap_count"],
      row["missing_revisit_count"],
      row["target_revisit_gap_count"],
      row["revisit_shortfall_count"],
      row["coverage_shortfall_count"],
      row["target_coverage_gap_count"],
      row["coverage_gap_count"]
    ]
    |> Enum.map(&ScalarValues.numeric_or_nil(&1))
    |> Enum.find(&is_number/1)
  end

  defp required_observations_from_score_terms(row) do
    case score_term_target_gap(row) do
      gap when is_number(gap) and gap > 0.0 ->
        planned_observations = planned_observations(row)
        planned_count = planned_observations || ObjectiveSatisfactionMetrics.planned_contacts(row)

        planned_count + gap

      _gap ->
        nil
    end
  end

  defp required_observations_from_direct_gap(row) do
    case direct_target_gap(row) do
      gap when is_number(gap) and gap > 0.0 ->
        planned_observations = planned_observations(row)
        planned_count = planned_observations || ObjectiveSatisfactionMetrics.planned_contacts(row)

        planned_count + gap

      _gap ->
        nil
    end
  end

  defp positive_number?(value), do: is_number(value) and value > 0.0

  defp ceil_count(value) when is_integer(value), do: max(value, 0)
  defp ceil_count(value) when is_float(value), do: value |> Float.ceil() |> trunc() |> max(0)

  defp maybe_append_reason(reasons, true, reason), do: [reason | reasons]
  defp maybe_append_reason(reasons, false, _reason), do: reasons
end
