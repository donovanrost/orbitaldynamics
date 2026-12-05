defmodule OrbitalDynamics.CampaignPlanner.ActivitySourceRows do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.SourceRowTuples

  alias __MODULE__.OperationalTimelineRows
  alias __MODULE__.PressureRows
  alias __MODULE__.RealizedRows

  def prior_plan_planned_activity_rows_with_source(prior_plan),
    do: OperationalTimelineRows.prior_plan_planned_activity_rows_with_source(prior_plan)

  def prior_plan_planned_activity_rows(prior_plan) do
    prior_plan
    |> prior_plan_planned_activity_rows_with_source()
    |> SourceRowTuples.rows()
  end

  def mission_state_planned_activity_rows_with_source(mission_state),
    do: OperationalTimelineRows.mission_state_planned_activity_rows_with_source(mission_state)

  def mission_state_planned_activity_rows(mission_state) do
    mission_state
    |> mission_state_planned_activity_rows_with_source()
    |> SourceRowTuples.rows()
  end

  def prior_plan_proposed_contact_rows_with_source(prior_plan),
    do: OperationalTimelineRows.prior_plan_proposed_contact_rows_with_source(prior_plan)

  def prior_plan_proposed_contact_rows(prior_plan) do
    prior_plan
    |> prior_plan_proposed_contact_rows_with_source()
    |> SourceRowTuples.rows()
  end

  def mission_state_proposed_contact_rows_with_source(mission_state),
    do: OperationalTimelineRows.mission_state_proposed_contact_rows_with_source(mission_state)

  def mission_state_proposed_contact_rows(mission_state) do
    mission_state
    |> mission_state_proposed_contact_rows_with_source()
    |> SourceRowTuples.rows()
  end

  def prior_plan_planned_activity_pressure_rows_with_source(prior_plan) do
    prior_plan
    |> prior_plan_planned_activity_rows_with_source()
    |> PressureRows.operational_timeline_pressure_rows_with_source()
  end

  def mission_state_planned_activity_pressure_rows_with_source(mission_state) do
    mission_state
    |> mission_state_planned_activity_rows_with_source()
    |> PressureRows.operational_timeline_pressure_rows_with_source()
  end

  def prior_plan_proposed_contact_pressure_rows_with_source(prior_plan) do
    prior_plan
    |> prior_plan_proposed_contact_rows_with_source()
    |> PressureRows.operational_timeline_pressure_rows_with_source()
  end

  def mission_state_proposed_contact_pressure_rows_with_source(mission_state) do
    mission_state
    |> mission_state_proposed_contact_rows_with_source()
    |> PressureRows.operational_timeline_pressure_rows_with_source()
  end

  def prior_plan_realized_activity_rows_with_source(prior_plan),
    do: RealizedRows.prior_plan_realized_activity_rows_with_source(prior_plan)

  def prior_plan_realized_activity_rows(prior_plan) do
    prior_plan
    |> prior_plan_realized_activity_rows_with_source()
    |> SourceRowTuples.rows()
  end

  def prior_plan_realized_activity_pressure_rows_with_source(prior_plan) do
    prior_plan
    |> prior_plan_realized_activity_rows_with_source()
    |> PressureRows.realized_activity_pressure_rows_with_source()
  end

  def mission_state_realized_activity_rows_with_source(mission_state, prior_plan),
    do: RealizedRows.mission_state_realized_activity_rows_with_source(mission_state, prior_plan)

  def mission_state_realized_activity_rows(mission_state, prior_plan) do
    mission_state
    |> mission_state_realized_activity_rows_with_source(prior_plan)
    |> SourceRowTuples.rows()
  end

  def mission_state_realized_activity_pressure_rows_with_source(mission_state, prior_plan) do
    mission_state
    |> mission_state_realized_activity_rows_with_source(prior_plan)
    |> PressureRows.realized_activity_pressure_rows_with_source()
  end
end
