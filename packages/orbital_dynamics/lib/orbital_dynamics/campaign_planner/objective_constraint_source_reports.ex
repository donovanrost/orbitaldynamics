defmodule OrbitalDynamics.CampaignPlanner.ObjectiveConstraintSourceReports do
  @moduledoc false

  # Constraint, objective satisfaction, objective tradeoff and score term
  # reports. Mission state result artifacts are read from the mission state
  # as given; a source report input with no direct report falls back to the
  # key-stringified mission state's result artifacts.

  alias __MODULE__.PressureRows
  alias OrbitalDynamics.CampaignPlanner.SourceReports.Collection

  @constraint_keys ["source_constraint_report", "constraint_report"]
  @objective_satisfaction_keys [
    "source_objective_satisfaction_report",
    "objective_satisfaction_report"
  ]
  @objective_tradeoff_keys ["source_objective_tradeoff_report", "objective_tradeoff_report"]
  @score_term_keys ["source_score_term_report", "score_term_report"]

  def constraint_reports(mission_state), do: reports(mission_state, @constraint_keys)
  def prior_constraint_reports(prior_plan), do: prior_plan_reports(prior_plan, @constraint_keys)

  def objective_satisfaction_reports(mission_state),
    do: reports(mission_state, @objective_satisfaction_keys)

  def prior_objective_satisfaction_reports(prior_plan),
    do: prior_plan_reports(prior_plan, @objective_satisfaction_keys)

  def objective_tradeoff_reports(mission_state),
    do: reports(mission_state, @objective_tradeoff_keys)

  def prior_objective_tradeoff_reports(prior_plan),
    do: prior_plan_reports(prior_plan, @objective_tradeoff_keys)

  def score_term_reports(mission_state), do: reports(mission_state, @score_term_keys)
  def prior_score_term_reports(prior_plan), do: prior_plan_reports(prior_plan, @score_term_keys)

  def candidate_refresh_source_inputs(mission_state) do
    Collection.candidate_refresh_inputs(
      mission_state,
      Enum.flat_map(
        [
          @constraint_keys,
          @objective_satisfaction_keys,
          @objective_tradeoff_keys,
          @score_term_keys
        ],
        fn [source_key, canonical_key] = keys ->
          [
            {source_key, &source_input(&1, keys)},
            {canonical_key, &direct(&1, canonical_key)}
          ]
        end
      )
    )
  end

  def pressure_rows(reports), do: PressureRows.pressure_rows(reports)

  def objective_tradeoff_pressure_rows(reports),
    do: PressureRows.objective_tradeoff_pressure_rows(reports)

  defp reports(mission_state, keys) do
    Collection.direct(Collection.stringified(mission_state), "mission_state", keys) ++
      Collection.embedded(mission_state, "mission_state", keys)
  end

  defp prior_plan_reports(prior_plan, keys) do
    prior_plan = Collection.stringified(prior_plan)

    Collection.direct_maps(prior_plan, "prior_plan", keys) ++
      Collection.embedded(prior_plan, "prior_plan", keys)
  end

  defp source_input(mission_state, [source_key | _keys] = keys) do
    mission_state
    |> direct(source_key)
    |> Collection.or_else(fn ->
      Collection.embedded(Collection.stringify(mission_state), "mission_state", keys)
    end)
  end

  defp direct(mission_state, key),
    do: Collection.direct(Collection.stringified(mission_state), "mission_state", [key])
end
