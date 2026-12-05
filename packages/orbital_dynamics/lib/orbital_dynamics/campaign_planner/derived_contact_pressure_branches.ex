defmodule OrbitalDynamics.CampaignPlanner.DerivedContactPressureBranches do
  @moduledoc false

  alias OrbitalDynamics.CampaignEvidence.Families.ContactAllocation.Branches,
    as: ContactAllocationBranches

  alias OrbitalDynamics.CampaignEvidence.Families.Collect

  alias OrbitalDynamics.CampaignPlanner.{
    ContactContentionSourceReports,
    ContactFilterSourceReports
  }

  alias OrbitalDynamics.CampaignEvidence.Families.ContactFilter.Branches,
    as: ContactFilterBranches

  alias OrbitalDynamics.CampaignEvidence.Families.ContactContention.Branches,
    as: ContactContentionBranches

  def build(prior_plan, mission_state) do
    []
    |> Kernel.++(prior_contact_filter(prior_plan))
    |> Kernel.++(mission_contact_filter(mission_state))
    |> Kernel.++(mission_contact_contention(mission_state))
    |> Kernel.++(prior_contact_contention_resolution(prior_plan))
    |> Kernel.++(mission_contact_contention_resolution(mission_state))
    |> Kernel.++(prior_contact_allocation(prior_plan))
    |> Kernel.++(prior_contact_allocation_summary(prior_plan))
    |> Kernel.++(mission_contact_allocation(mission_state))
    |> Kernel.++(mission_contact_allocation_summary(mission_state))
  end

  defp prior_contact_filter(prior_plan) do
    prior_plan
    |> ContactFilterSourceReports.prior_plan_reports()
    |> ContactFilterBranches.from_reports()
  end

  defp mission_contact_filter(mission_state) do
    mission_state
    |> ContactFilterSourceReports.reports()
    |> ContactFilterBranches.from_reports()
  end

  defp mission_contact_contention(mission_state) do
    mission_state
    |> ContactContentionSourceReports.contention_reports()
    |> ContactContentionBranches.conflicts_from_reports()
  end

  defp prior_contact_contention_resolution(prior_plan) do
    prior_plan
    |> ContactContentionSourceReports.prior_resolution_reports()
    |> ContactContentionBranches.resolutions_from_reports()
  end

  defp mission_contact_contention_resolution(mission_state) do
    mission_state
    |> ContactContentionSourceReports.resolution_reports()
    |> ContactContentionBranches.resolutions_from_reports()
  end

  defp prior_contact_allocation(prior_plan) do
    prior_plan
    |> then(&Collect.prior_plan_reports(:contact_allocation, &1))
    |> ContactAllocationBranches.from_reports()
  end

  defp prior_contact_allocation_summary(prior_plan) do
    prior_plan
    |> then(&Collect.prior_plan_summaries(:contact_allocation, &1))
    |> ContactAllocationBranches.from_summaries()
  end

  defp mission_contact_allocation(mission_state) do
    mission_state
    |> then(&Collect.mission_state_reports(:contact_allocation, &1))
    |> ContactAllocationBranches.from_reports()
  end

  defp mission_contact_allocation_summary(mission_state) do
    mission_state
    |> then(&Collect.mission_state_summaries(:contact_allocation, &1))
    |> ContactAllocationBranches.from_summaries()
  end
end
